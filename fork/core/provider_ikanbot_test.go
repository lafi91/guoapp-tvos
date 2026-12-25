package core

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"golang.org/x/net/html"
)

func TestIkanbotSignToken(t *testing.T) {
	// currentID tail = "1234"
	// d=1 -> start=2, take [2:10]
	// d=2 -> start=3, take [3:11]
	// d=3 -> start=1, take [1:9]
	// d=4 -> start=2, take [2:10]
	token := "xxAAAAAAAAyyyBBBBBBBBzCCCCCCCCwwDDDDDDDD"
	got := ikanbotSignToken("991234", token)
	want := "AAAAAAAABBBBBBBBCCCCCCCCDDDDDDDD"
	if got != want {
		t.Fatalf("ikanbotSignToken mismatch: got %q, want %q", got, want)
	}
	if ikanbotSignToken("123", token) != "" {
		t.Fatal("expected empty token for short currentID")
	}
	if ikanbotSignToken("12ab", token) != "" {
		t.Fatal("expected empty token for non-digit tail")
	}
	if ikanbotSignToken("1234", "short") != "" {
		t.Fatal("expected empty token for short e_token")
	}
}

func TestIkanbotParseCardsAndSearch(t *testing.T) {
	rawCatalog := `<html><body>
	  <a class="item" href="/play/88801"><img data-src="//img9.doubanio.com/view/a.jpg" alt="测试电影" /></a>
	  <a class="item" href="/play/88802"><img src="https://img9.doubanio.com/view/b.jpg" /><p>备用标题</p></a>
	  <a href="/hot/index-movie-热门-p-5.html">5</a>
	</body></html>`
	doc, err := html.Parse(strings.NewReader(rawCatalog))
	if err != nil {
		t.Fatal(err)
	}
	items := parseIkanbotCards(doc, "movie-热门")
	if len(items) != 2 {
		t.Fatalf("expected 2 catalog items, got %d", len(items))
	}
	if items[0].ID != "ikanbot:88801" || items[0].Title != "测试电影" || items[0].CategoryName != "电影" ||
		items[0].Cover != "https://img3.doubanio.com/view/a.jpg" {
		t.Fatalf("unexpected first catalog item: %+v", items[0])
	}
	if items[1].ID != "ikanbot:88802" || items[1].Title != "备用标题" {
		t.Fatalf("unexpected second catalog item: %+v", items[1])
	}
	if pages := ikanbotPageCount(rawCatalog, 1, len(items)); pages != 5 {
		t.Fatalf("expected 5 pages, got %d", pages)
	}

	rawSearch := `<html><body>
	  <div class="media">
	    <img data-src="https://img9.doubanio.com/view/s.jpg" alt="备用名" />
	    <a class="title-text" href="/play/77701">星际穿越</a>
	    <span class="label">HD中字</span>
	    <p class="small">2014 / 美国 / 科幻</p>
	  </div>
	</body></html>`
	sdoc, err := html.Parse(strings.NewReader(rawSearch))
	if err != nil {
		t.Fatal(err)
	}
	found := parseIkanbotSearchCards(sdoc)
	if len(found) != 1 || found[0].ID != "ikanbot:77701" || found[0].Title != "星际穿越" ||
		found[0].Remark != "HD中字" || found[0].Desc != "2014 / 美国 / 科幻" {
		t.Fatalf("unexpected search results: %+v", found)
	}
}

func TestIkanbotDetailAndMultiLineResolve(t *testing.T) {
	eToken := "xxAAAAAAAAyyyBBBBBBBBzCCCCCCCCwwDDDDDDDD"
	wantSigned := "AAAAAAAABBBBBBBBCCCCCCCCDDDDDDDD"

	var gotPlayReferer, gotAPIReferer, gotToken string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/play/991234":
			gotPlayReferer = r.Header.Get("Referer")
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			_, _ = io.WriteString(w, `<html><body>
			  <h1 id="video_title">测试剧集</h1>
			  <img class="cover" data-src="https://img9.doubanio.com/view/poster.jpg" />
			  <input type="hidden" id="current_id" value="991234" />
			  <input type="hidden" id="e_token" value="`+eToken+`" />
			  <input type="hidden" id="mtype" value="2" />
			  <h3 class="meta">2026</h3>
			  <h3 class="meta">中国大陆 / 剧情</h3>
			</body></html>`)
		case "/api/getResN":
			gotAPIReferer = r.Header.Get("Referer")
			gotToken = r.URL.Query().Get("token")
			entries1, _ := json.Marshal([]map[string]string{
				{
					"flag": "1080P线路A",
					"url":  "第1集$https://cdn-a.example/ep1.m3u8$extra#第2集$https://cdn-a.example/ep2.m3u8",
				},
				{
					"flag": "720P线路B",
					"url":  "第1集$https://cdn-b.example/ep1.m3u8",
				},
			})
			resp, _ := json.Marshal(map[string]any{
				"state": 1,
				"data": map[string]any{
					"list": []map[string]string{{"resData": string(entries1)}},
				},
			})
			w.Header().Set("Content-Type", "application/json")
			_, _ = w.Write(resp)
		default:
			http.NotFound(w, r)
		}
	}))
	defer server.Close()

	d := &Downloader{
		cfg:           Config{Retries: 1},
		client:        server.Client(),
		limiter:       newRequestLimiter(4, 0),
		providerHosts: map[string]string{sourceIkanbot: server.URL},
	}
	// 覆盖默认 base URL 以便测试直连本地 httptest。
	origBase := ikanbotBaseURLOverride
	ikanbotBaseURLOverride = server.URL
	defer func() { ikanbotBaseURLOverride = origBase }()

	drama, chapters, err := d.fetchIkanbotDetail(context.Background(), "991234")
	if err != nil {
		t.Fatalf("fetchIkanbotDetail failed: %v", err)
	}
	if gotPlayReferer != ikanbotSafeReferer {
		t.Fatalf("expected play page safe referer %q, got %q", ikanbotSafeReferer, gotPlayReferer)
	}
	if gotToken != wantSigned {
		t.Fatalf("expected signed token %q, got %q", wantSigned, gotToken)
	}
	if !strings.HasSuffix(gotAPIReferer, "/play/991234") {
		t.Fatalf("expected API referer ending in /play/991234, got %q", gotAPIReferer)
	}
	if drama.Title != "测试剧集" || drama.OnlineDate != "2026" || len(chapters) != 2 {
		t.Fatalf("unexpected detail result: drama=%+v chapters=%d", drama, len(chapters))
	}

	media, err := d.resolveIkanbotMedia(context.Background(), Task{
		DramaID: drama.ID,
		Chapter: chapters[0],
		Index:   1,
	})
	if err != nil {
		t.Fatalf("resolveIkanbotMedia failed: %v", err)
	}
	if media.URL != "https://cdn-a.example/ep1.m3u8" || len(media.Variants) != 2 {
		t.Fatalf("unexpected resolved media: %+v", media)
	}
	if media.Variants[0].Quality != 1080 || media.Variants[1].URL != "https://cdn-b.example/ep1.m3u8" {
		t.Fatalf("unexpected media variants: %+v", media.Variants)
	}
}

func TestCustomThreeSourceRestriction(t *testing.T) {
	orig := buildAllSources
	defer func() { buildAllSources = orig }()

	buildAllSources = "true"
	for _, allowed := range []string{sourceHongguo, sourceIkanbot, sourceHanxiaoquan} {
		if !nativeSourceAvailable(allowed) {
			t.Fatalf("expected %s to be available when buildAllSources=true", allowed)
		}
	}
	for _, blocked := range []string{
		sourceHuangdou, sourceHuangguoAI, sourceHuangguoVideo, sourceCloudFront,
		sourceDSD, sourceSorani, sourceGuipian, sourceHuangju, sourceYeguo,
		sourceJinguoDuanju, sourceJinguo, sourceHeitao, sourceBeabox,
	} {
		if nativeSourceAvailable(blocked) {
			t.Fatalf("expected %s to be blocked in custom 3-source build", blocked)
		}
	}
}
