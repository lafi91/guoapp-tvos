package core

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/net/html"
)

const (
	ikanbotBaseURL     = "https://www.ikanbot.com"
	ikanbotSafeReferer = "https://www.google.com/"
	ikanbotUserAgent   = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
	ikanbotPageSize    = 36
	ikanbotMaxLines    = 40
	ikanbotLineTTL     = 10 * time.Minute
	ikanbotMaxCache    = 256
)

var ikanbotBaseURLOverride string

var ikanbotCategories = []nativeCategory{
	{ID: "movie-热门", Name: "热门电影"},
	{ID: "tv-热门", Name: "热门剧集"},
	{ID: "tv-国产剧", Name: "国产剧"},
	{ID: "tv-日剧", Name: "日剧"},
	{ID: "tv-韩剧", Name: "韩剧"},
	{ID: "tv-美剧", Name: "美剧"},
	{ID: "tv-英剧", Name: "英剧"},
	{ID: "tv-港剧", Name: "港剧"},
	{ID: "tv-日本动画", Name: "日本动画"},
	{ID: "tv-综艺", Name: "综艺"},
	{ID: "tv-纪录片", Name: "纪录片"},
}

var (
	reIkanbotPlayHref  = regexp.MustCompile(`^/play/(\d+)`)
	reIkanbotPageLink  = regexp.MustCompile(`-p-(\d+)\.html`)
	reIkanbotDoubanImg = regexp.MustCompile(`(?i)^(https?://)img9\.doubanio\.com/`)
	reIkanbotMediaExt  = regexp.MustCompile(`(?i)\.(m3u8|mp4|ts)(\?|$|#)`)
	reIkanbotQuality   = regexp.MustCompile(`(2160|1440|1080|720|480)`)
	reIkanbotNumber    = regexp.MustCompile(`(\d+)`)
	reIkanbotYear      = regexp.MustCompile(`^(19|20)\d{2}$`)
	reIkanbotTag       = regexp.MustCompile(`<[^>]+>`)
)

type ikanbotEpisode struct {
	Name  string
	URL   string
	Order int
}

type ikanbotLine struct {
	Flag     string
	Episodes []ikanbotEpisode
}

type ikanbotPlayMeta struct {
	Title     string
	Cover     string
	Desc      string
	CurrentID string
	Token     string
	MType     string
	Texts     []string
}

type ikanbotLineCacheEntry struct {
	lines     []ikanbotLine
	expiresAt time.Time
}

var ikanbotLinesStore = struct {
	mu      sync.Mutex
	entries map[string]ikanbotLineCacheEntry
}{
	entries: map[string]ikanbotLineCacheEntry{},
}

func validIkanbotCategory(category string) bool {
	category = strings.TrimSpace(category)
	if category == "" {
		return true
	}
	if len(category) > 32 || strings.ContainsAny(category, "|/\\\x00\r\n") {
		return false
	}
	for _, entry := range ikanbotCategories {
		if entry.ID == category {
			return true
		}
	}
	return false
}

func ikanbotNumericID(value string) bool {
	value = strings.TrimSpace(value)
	if value == "" || len(value) > 12 {
		return false
	}
	number, err := strconv.Atoi(value)
	return err == nil && number > 0
}

func ikanbotKindOf(category string) string {
	if strings.HasPrefix(category, "movie-") {
		return "电影"
	}
	return "剧集"
}

func ikanbotClean(text string) string {
	if text == "" {
		return ""
	}
	text = reIkanbotTag.ReplaceAllString(text, "")
	text = guipianUnescape(text)
	text = strings.ReplaceAll(text, "\u3000", " ")
	return strings.Join(strings.Fields(text), " ")
}

func ikanbotFixURL(raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	if strings.HasPrefix(raw, "//") {
		raw = "https:" + raw
	}
	if !strings.HasPrefix(raw, "http") {
		return ""
	}
	raw = reIkanbotDoubanImg.ReplaceAllString(raw, "${1}img3.doubanio.com/")
	parsed, err := url.Parse(raw)
	if err != nil || !validNativeCoverURL(parsed) {
		return ""
	}
	return parsed.String()
}

func ikanbotFixMediaURL(raw string) string {
	value := strings.TrimSpace(raw)
	if value == "" {
		return ""
	}
	value = strings.ReplaceAll(value, `\/`, `/`)
	if strings.HasPrefix(value, "//") {
		value = "https:" + value
	}
	lower := strings.ToLower(value)
	if !strings.HasPrefix(lower, "http://") && !strings.HasPrefix(lower, "https://") {
		return ""
	}
	parsed, err := url.Parse(value)
	if err != nil || parsed.Hostname() == "" || parsed.User != nil {
		return ""
	}
	if !reIkanbotMediaExt.MatchString(value) && !strings.Contains(lower, ".m3u8") {
		return ""
	}
	return value
}

func ikanbotLineQuality(flag string) int {
	match := reIkanbotQuality.FindStringSubmatch(strings.ToLower(flag))
	if len(match) < 2 {
		return 0
	}
	value, err := strconv.Atoi(match[1])
	if err != nil || value < 480 || value > 2160 {
		return 0
	}
	return value
}

// 复刻页面 get_tks：取影片 ID 末 4 位，每位数字 n 得步长 n%3+1，
// 从令牌当前位置截 8 字符并推进 start+8 位。算错接口返回 -401。
func ikanbotSignToken(currentID, token string) string {
	cid := strings.TrimSpace(currentID)
	eToken := strings.TrimSpace(token)
	if len(cid) < 4 || len(eToken) < 16 {
		return ""
	}
	tail := cid[len(cid)-4:]
	rest := eToken
	var out strings.Builder
	for i := 0; i < len(tail); i++ {
		ch := tail[i]
		if ch < '0' || ch > '9' {
			return ""
		}
		start := int(ch-'0')%3 + 1
		if start+8 > len(rest) {
			return ""
		}
		out.WriteString(rest[start : start+8])
		rest = rest[start+8:]
	}
	return out.String()
}

type ikanbotEpisodePair struct {
	Name string
	URL  string
}

func ikanbotSplitEpisodes(raw string) []ikanbotEpisodePair {
	parts := strings.Split(raw, "#")
	pairs := make([]ikanbotEpisodePair, 0, len(parts))
	for _, piece := range parts {
		piece = strings.TrimSpace(piece)
		if piece == "" {
			continue
		}
		at := strings.IndexByte(piece, '$')
		if at < 0 {
			continue
		}
		name := strings.TrimSpace(piece[:at])
		address := strings.TrimSpace(piece[at+1:])
		// 少数线路在地址后再挂一个 "$线路名"，带着会 500。
		if extra := strings.IndexByte(address, '$'); extra >= 0 {
			address = strings.TrimSpace(address[:extra])
		}
		if address != "" {
			pairs = append(pairs, ikanbotEpisodePair{Name: name, URL: address})
		}
	}
	return pairs
}

func parseIkanbotLines(body []byte) ([]ikanbotLine, error) {
	var payload struct {
		State   int    `json:"state"`
		Message string `json:"message"`
		Data    struct {
			List []struct {
				ResData string `json:"resData"`
			} `json:"list"`
		} `json:"data"`
	}
	if err := json.Unmarshal(body, &payload); err != nil {
		return nil, errors.New("爱看机器人线路返回无法解析")
	}
	if payload.State != 1 {
		msg := strings.TrimSpace(payload.Message)
		if msg == "" {
			msg = "unauthorized"
		}
		return nil, fmt.Errorf("爱看机器人线路获取失败：%s", msg)
	}

	var lines []ikanbotLine
	seenLines := map[string]bool{}
	for _, row := range payload.Data.List {
		if strings.TrimSpace(row.ResData) == "" {
			continue
		}
		var entries []struct {
			Flag string `json:"flag"`
			URL  string `json:"url"`
		}
		if err := json.Unmarshal([]byte(row.ResData), &entries); err != nil || len(entries) == 0 {
			continue
		}
		for _, entry := range entries {
			pairs := ikanbotSplitEpisodes(entry.URL)
			episodes := make([]ikanbotEpisode, 0, len(pairs))
			seenOrders := map[int]bool{}
			var sig strings.Builder
			for index, pair := range pairs {
				address := ikanbotFixMediaURL(pair.URL)
				if address == "" {
					continue
				}
				name := ikanbotClean(pair.Name)
				order := index + 1
				if match := reIkanbotNumber.FindStringSubmatch(name); len(match) > 1 {
					if parsed, err := strconv.Atoi(match[1]); err == nil && parsed > 0 && parsed <= 100000 {
						order = parsed
					}
				}
				if seenOrders[order] {
					continue
				}
				seenOrders[order] = true
				episodes = append(episodes, ikanbotEpisode{Name: name, URL: address, Order: order})
				sig.WriteString(address)
				sig.WriteByte('\n')
			}
			signature := sig.String()
			if len(episodes) == 0 || seenLines[signature] {
				continue
			}
			seenLines[signature] = true
			lines = append(lines, ikanbotLine{Flag: strings.TrimSpace(entry.Flag), Episodes: episodes})
		}
	}
	sort.SliceStable(lines, func(i, j int) bool {
		return len(lines[i].Episodes) > len(lines[j].Episodes)
	})
	if len(lines) > ikanbotMaxLines {
		lines = lines[:ikanbotMaxLines]
	}
	if len(lines) == 0 {
		return nil, errors.New("爱看机器人暂无可播放线路")
	}
	return lines, nil
}

func (d *Downloader) fetchIkanbotCategories() []nativeCategory {
	return append([]nativeCategory(nil), ikanbotCategories...)
}

func (d *Downloader) ikanbotSiteURL() string {
	return strings.TrimRight(firstNonEmpty(ikanbotBaseURLOverride, d.providerBaseURL(sourceIkanbot)), "/")
}

func (d *Downloader) ikanbotGetPage(ctx context.Context, pathOrURL, referer string) (string, *html.Node, error) {
	site := d.ikanbotSiteURL()
	full := pathOrURL
	if !strings.HasPrefix(full, "http://") && !strings.HasPrefix(full, "https://") {
		full = site + pathOrURL
	}
	// Cloudflare 托管质询规避：/play/{id} 带同源 Referer 会触发质询，改用外部 Referer。
	ref := firstNonEmpty(referer, site+"/")
	if strings.Contains(full, "/play/") {
		ref = ikanbotSafeReferer
	}
	pageCtx := context.WithValue(ctx, providerTextUserAgentKey{}, ikanbotUserAgent)
	body, err := d.fetchProviderText(pageCtx, full, ref)
	if err != nil {
		return "", nil, err
	}
	if len(body) > 4<<20 {
		return "", nil, errors.New("爱看机器人页面过大")
	}
	root, err := html.Parse(strings.NewReader(body))
	if err != nil {
		return "", nil, err
	}
	return body, root, nil
}

func ikanbotFirstElement(root *html.Node, match func(*html.Node) bool) *html.Node {
	nodes := providerHTMLNodes(root, func(node *html.Node) bool {
		return node.Type == html.ElementNode && match(node)
	})
	if len(nodes) > 0 {
		return nodes[0]
	}
	return nil
}

func parseIkanbotCards(root *html.Node, category string) []Drama {
	cards := providerHTMLNodes(root, func(node *html.Node) bool {
		return node.Type == html.ElementNode && providerHTMLClass(node, "item")
	})
	items := make([]Drama, 0, ikanbotPageSize)
	seen := map[string]bool{}
	for _, card := range cards {
		match := reIkanbotPlayHref.FindStringSubmatch(providerHTMLAttr(card, "href"))
		if len(match) < 2 || !ikanbotNumericID(match[1]) {
			continue
		}
		id := match[1]
		if seen[id] {
			continue
		}
		image := ikanbotFirstElement(card, func(node *html.Node) bool { return node.Data == "img" })
		title := ""
		if image != nil {
			title = ikanbotClean(providerHTMLAttr(image, "alt"))
		}
		if title == "" {
			if p := ikanbotFirstElement(card, func(node *html.Node) bool { return node.Data == "p" }); p != nil {
				title = ikanbotClean(providerHTMLText(p))
			}
		}
		if title == "" {
			continue
		}
		cover := ""
		if image != nil {
			cover = ikanbotFixURL(firstNonEmpty(providerHTMLAttr(image, "data-src"), providerHTMLAttr(image, "src")))
		}
		seen[id] = true
		items = append(items, Drama{
			ID:           providerDramaID(sourceIkanbot, id),
			Source:       sourceIkanbot,
			SourceID:     id,
			Title:        truncate(title, 512),
			Name:         truncate(title, 512),
			Cover:        cover,
			CoverURL:     cover,
			CategoryName: ikanbotKindOf(category),
			ChannelName:  "爱看机器人",
		})
		if len(items) > 500 {
			break
		}
	}
	return items
}

func parseIkanbotSearchCards(root *html.Node) []Drama {
	blocks := providerHTMLNodes(root, func(node *html.Node) bool {
		return node.Type == html.ElementNode && providerHTMLClass(node, "media")
	})
	items := make([]Drama, 0, len(blocks))
	seen := map[string]bool{}
	for _, block := range blocks {
		link := ikanbotFirstElement(block, func(node *html.Node) bool {
			return node.Data == "a" && providerHTMLClass(node, "title-text") && reIkanbotPlayHref.MatchString(providerHTMLAttr(node, "href"))
		})
		if link == nil {
			continue
		}
		match := reIkanbotPlayHref.FindStringSubmatch(providerHTMLAttr(link, "href"))
		if len(match) < 2 || !ikanbotNumericID(match[1]) {
			continue
		}
		id := match[1]
		if seen[id] {
			continue
		}
		title := ikanbotClean(providerHTMLText(link))
		image := ikanbotFirstElement(block, func(node *html.Node) bool { return node.Data == "img" })
		if title == "" && image != nil {
			title = ikanbotClean(providerHTMLAttr(image, "alt"))
		}
		if title == "" {
			continue
		}
		cover := ""
		if image != nil {
			cover = ikanbotFixURL(firstNonEmpty(providerHTMLAttr(image, "data-src"), providerHTMLAttr(image, "src")))
		}
		remark := ""
		if label := providerHTMLFirstClass(block, "label"); label != nil {
			remark = truncate(ikanbotClean(providerHTMLText(label)), 64)
		}
		desc := ""
		if small := providerHTMLFirstClass(block, "small"); small != nil {
			desc = truncate(ikanbotClean(providerHTMLText(small)), 512)
		}
		seen[id] = true
		items = append(items, Drama{
			ID:           providerDramaID(sourceIkanbot, id),
			Source:       sourceIkanbot,
			SourceID:     id,
			Title:        truncate(title, 512),
			Name:         truncate(title, 512),
			Cover:        cover,
			CoverURL:     cover,
			CategoryName: "剧集",
			Remark:       remark,
			Desc:         desc,
			Intro:        desc,
			ChannelName:  "爱看机器人",
		})
		if len(items) > 100 {
			break
		}
	}
	return items
}

func ikanbotPageCount(body string, page, count int) int {
	maxPage := page
	for _, match := range reIkanbotPageLink.FindAllStringSubmatch(body, -1) {
		if value, err := strconv.Atoi(match[1]); err == nil && value > maxPage && value < 100000 {
			maxPage = value
		}
	}
	if maxPage > page {
		return maxPage
	}
	if count >= ikanbotPageSize {
		return page + 1
	}
	return page
}

func parseIkanbotPlayPage(root *html.Node, sourceID string) (ikanbotPlayMeta, error) {
	titleNode := ikanbotFirstElement(root, func(node *html.Node) bool {
		return node.Data == "h1" && providerHTMLAttr(node, "id") == "video_title"
	})
	title := ""
	if titleNode != nil {
		title = ikanbotClean(providerHTMLText(titleNode))
	}
	if title == "" {
		return ikanbotPlayMeta{}, errors.New("爱看机器人详情缺少视频名称")
	}

	cover := ""
	if coverNode := ikanbotFirstElement(root, func(node *html.Node) bool {
		return node.Data == "img" && providerHTMLClass(node, "cover") && providerHTMLAttr(node, "data-src") != ""
	}); coverNode != nil {
		cover = ikanbotFixURL(providerHTMLAttr(coverNode, "data-src"))
	}
	if cover == "" {
		if anyImg := ikanbotFirstElement(root, func(node *html.Node) bool {
			return node.Data == "img" && providerHTMLAttr(node, "data-src") != ""
		}); anyImg != nil {
			cover = ikanbotFixURL(providerHTMLAttr(anyImg, "data-src"))
		}
	}

	hidden := func(id string) string {
		node := ikanbotFirstElement(root, func(item *html.Node) bool {
			return item.Data == "input" && providerHTMLAttr(item, "id") == id
		})
		if node == nil {
			return ""
		}
		return strings.TrimSpace(providerHTMLAttr(node, "value"))
	}
	currentID := firstNonEmpty(hidden("current_id"), sourceID)
	token := hidden("e_token")
	mType := firstNonEmpty(hidden("mtype"), "1")
	if currentID == "" || token == "" {
		return ikanbotPlayMeta{}, errors.New("爱看机器人缺少播放令牌，请刷新页面重试")
	}

	metas := providerHTMLNodes(root, func(node *html.Node) bool {
		return node.Type == html.ElementNode && node.Data == "h3" && providerHTMLClass(node, "meta")
	})
	texts := make([]string, 0, len(metas))
	for _, meta := range metas {
		if value := ikanbotClean(providerHTMLText(meta)); value != "" {
			texts = append(texts, value)
		}
	}

	return ikanbotPlayMeta{
		Title:     title,
		Cover:     cover,
		Desc:      strings.Join(texts, " · "),
		CurrentID: currentID,
		Token:     token,
		MType:     mType,
		Texts:     texts,
	}, nil
}

func (d *Downloader) ikanbotFetchLines(ctx context.Context, sourceID string, meta *ikanbotPlayMeta) ([]ikanbotLine, error) {
	currentID := sourceID
	token := ""
	mType := "1"
	if meta != nil {
		currentID = firstNonEmpty(meta.CurrentID, sourceID)
		token = meta.Token
		mType = firstNonEmpty(meta.MType, "1")
	}
	if token == "" {
		_, root, err := d.ikanbotGetPage(ctx, "/play/"+sourceID, "")
		if err != nil {
			return nil, err
		}
		parsed, err := parseIkanbotPlayPage(root, sourceID)
		if err != nil {
			return nil, err
		}
		currentID, token, mType = parsed.CurrentID, parsed.Token, parsed.MType
	}
	signed := ikanbotSignToken(currentID, token)
	if signed == "" {
		return nil, errors.New("爱看机器人播放令牌无效，请刷新详情")
	}
	if mType == "" {
		mType = "1"
	}

	site := d.ikanbotSiteURL()
	address := site + "/api/getResN?videoId=" + url.QueryEscape(currentID) +
		"&mtype=" + url.QueryEscape(mType) + "&token=" + url.QueryEscape(signed)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", ikanbotUserAgent)
	req.Header.Set("Referer", site+"/play/"+sourceID)
	req.Header.Set("Accept", "application/json, text/plain, */*")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")

	resp, err := d.doCatalogRequestWithTimeout(req, providerTimeout)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, (4<<20)+1))
	if err != nil {
		return nil, err
	}
	if len(body) > 4<<20 {
		return nil, errors.New("爱看机器人线路数据过大")
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 || catalogResponseBlockReason(resp, body) != "" {
		return nil, d.catalogResponseError(req, resp, body)
	}
	return parseIkanbotLines(body)
}

func (d *Downloader) ikanbotCachedLines(ctx context.Context, sourceID string, meta *ikanbotPlayMeta) ([]ikanbotLine, error) {
	key := d.ikanbotSiteURL() + "|" + sourceID
	now := time.Now()
	ikanbotLinesStore.mu.Lock()
	if entry, found := ikanbotLinesStore.entries[key]; found && now.Before(entry.expiresAt) && len(entry.lines) > 0 {
		lines := entry.lines
		ikanbotLinesStore.mu.Unlock()
		return lines, nil
	}
	ikanbotLinesStore.mu.Unlock()

	fresh, err := d.ikanbotFetchLines(ctx, sourceID, meta)
	if err != nil {
		return nil, err
	}

	ikanbotLinesStore.mu.Lock()
	if len(ikanbotLinesStore.entries) >= ikanbotMaxCache {
		for k, v := range ikanbotLinesStore.entries {
			if !now.Before(v.expiresAt) {
				delete(ikanbotLinesStore.entries, k)
			}
		}
		if len(ikanbotLinesStore.entries) >= ikanbotMaxCache {
			for k := range ikanbotLinesStore.entries {
				delete(ikanbotLinesStore.entries, k)
				break
			}
		}
	}
	ikanbotLinesStore.entries[key] = ikanbotLineCacheEntry{lines: fresh, expiresAt: now.Add(ikanbotLineTTL)}
	ikanbotLinesStore.mu.Unlock()
	return fresh, nil
}

func ikanbotLineEpisode(line ikanbotLine, order int) (ikanbotEpisode, bool) {
	for _, ep := range line.Episodes {
		if ep.Order == order {
			return ep, true
		}
	}
	if len(line.Episodes) == 1 && order == 1 {
		return line.Episodes[0], true
	}
	return ikanbotEpisode{}, false
}

func (d *Downloader) fetchIkanbotCatalogPage(ctx context.Context, page int, category, query string) ([]Drama, bool, error) {
	if page < 1 || page > 100000 {
		return nil, false, errors.New("爱看机器人目录页码无效")
	}
	if strings.TrimSpace(query) != "" {
		return d.searchIkanbot(ctx, page, query)
	}
	category = strings.TrimSpace(category)
	if !validIkanbotCategory(category) {
		return nil, false, errors.New("爱看机器人内容分类无效")
	}
	if category == "" {
		category = ikanbotCategories[0].ID
	}
	path := "/hot/index-" + category + ".html"
	if page > 1 {
		path = fmt.Sprintf("/hot/index-%s-p-%d.html", category, page)
	}
	body, root, err := d.ikanbotGetPage(ctx, path, "")
	if err != nil {
		return nil, false, err
	}
	items := parseIkanbotCards(root, category)
	if len(items) == 0 {
		return []Drama{}, false, nil
	}
	return items, page < ikanbotPageCount(body, page, len(items)), nil
}

func (d *Downloader) searchIkanbot(ctx context.Context, page int, query string) ([]Drama, bool, error) {
	keyword := strings.TrimSpace(query)
	if keyword == "" || len(keyword) > 256 {
		return []Drama{}, false, nil
	}
	if page > 1 {
		return []Drama{}, false, nil
	}
	_, root, err := d.ikanbotGetPage(ctx, "/search?q="+url.QueryEscape(keyword), "")
	if err != nil {
		return nil, false, err
	}
	return parseIkanbotSearchCards(root), false, nil
}

func (d *Downloader) fetchIkanbotDetail(ctx context.Context, sourceID string) (Drama, []Chapter, error) {
	id := strings.TrimSpace(sourceID)
	if !ikanbotNumericID(id) {
		return Drama{}, nil, errors.New("爱看机器人视频 ID 无效")
	}
	_, root, err := d.ikanbotGetPage(ctx, "/play/"+id, "")
	if err != nil {
		return Drama{}, nil, err
	}
	pageMeta, err := parseIkanbotPlayPage(root, id)
	if err != nil {
		return Drama{}, nil, err
	}
	lines, err := d.ikanbotCachedLines(ctx, id, &pageMeta)
	if err != nil {
		return Drama{}, nil, err
	}
	primary := lines[0]
	site := d.ikanbotSiteURL()
	chapters := make([]Chapter, 0, len(primary.Episodes))
	seenOrder := map[int]bool{}
	for index, ep := range primary.Episodes {
		order := ep.Order
		if order <= 0 {
			order = index + 1
		}
		if seenOrder[order] {
			continue
		}
		seenOrder[order] = true
		title := ep.Name
		if title == "" {
			title = fmt.Sprintf("第 %d 集", order)
		}
		chapters = append(chapters, Chapter{
			ID:             providerChapterID(sourceIkanbot, id, strconv.Itoa(order)),
			Source:         sourceIkanbot,
			Title:          truncate(title, 128),
			CurrentEpisode: rawEpisode(order),
			VideoURL:       ep.URL,
			PageURL:        site + "/play/" + id,
			Referer:        site + "/",
		})
	}
	sort.SliceStable(chapters, func(i, j int) bool {
		left, _ := strconv.Atoi(chapters[i].EpisodeString(i + 1))
		right, _ := strconv.Atoi(chapters[j].EpisodeString(j + 1))
		return left < right
	})
	if len(chapters) == 0 {
		return Drama{}, nil, errors.New("爱看机器人暂无可播放分集")
	}

	var tags []string
	year := ""
	for _, text := range pageMeta.Texts {
		if year == "" && reIkanbotYear.MatchString(text) {
			year = text
		}
		if strings.Contains(text, "/") && len(tags) < 16 {
			tags = append(tags, truncate(text, 64))
		}
	}
	drama := Drama{
		ID:           providerDramaID(sourceIkanbot, id),
		Source:       sourceIkanbot,
		SourceID:     id,
		Title:        truncate(pageMeta.Title, 512),
		Name:         truncate(pageMeta.Title, 512),
		Desc:         truncate(pageMeta.Desc, 12000),
		Intro:        truncate(pageMeta.Desc, 12000),
		Cover:        pageMeta.Cover,
		CoverURL:     pageMeta.Cover,
		OnlineDate:   year,
		Tags:         tags,
		TotalEpisode: len(chapters),
		EpisodeCount: len(chapters),
		ChannelName:  "爱看机器人",
		CategoryName: "影视",
	}
	return drama, chapters, nil
}

func (d *Downloader) resolveIkanbotMedia(ctx context.Context, task Task) (providerMedia, error) {
	source, sourceID, valid := splitProviderDramaID(task.DramaID)
	prefix := providerChapterID(sourceIkanbot, sourceID, "")
	if !valid || source != sourceIkanbot || !ikanbotNumericID(sourceID) || !strings.HasPrefix(task.Chapter.ID, prefix) {
		return providerMedia{}, errors.New("爱看机器人播放分集信息无效，请刷新详情")
	}
	payload := strings.TrimPrefix(task.Chapter.ID, prefix)
	referer := firstNonEmpty(task.Chapter.Referer, d.ikanbotSiteURL()+"/")

	var options []providerMedia
	seen := map[string]bool{}
	if order, err := strconv.Atoi(payload); err == nil && order > 0 && order <= 100000 {
		if lines, err := d.ikanbotCachedLines(ctx, sourceID, nil); err == nil {
			for _, line := range lines {
				ep, ok := ikanbotLineEpisode(line, order)
				if !ok || seen[ep.URL] {
					continue
				}
				seen[ep.URL] = true
				options = append(options, providerMedia{
					URL:     ep.URL,
					Referer: referer,
					Quality: ikanbotLineQuality(line.Flag),
				})
			}
		}
	}

	// 兜底：旧格式分集 ID 直接存地址，或线路接口临时失败时用详情地址。
	if len(options) == 0 {
		if direct := firstNonEmpty(ikanbotFixMediaURL(payload), ikanbotFixMediaURL(task.Chapter.VideoURL)); direct != "" {
			options = append(options, providerMedia{URL: direct, Referer: referer})
		}
	}
	if len(options) == 0 {
		return providerMedia{}, errors.New("爱看机器人该集没有可用线路，请刷新详情")
	}

	primary := options[0]
	media := providerMedia{
		URL:      primary.URL,
		Referer:  primary.Referer,
		Quality:  primary.Quality,
		Variants: append([]providerMedia(nil), options...),
	}
	return media, nil
}
