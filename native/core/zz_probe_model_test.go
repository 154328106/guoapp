package core

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"testing"
	"time"
)

// 临时探测：dump 一个 video_model/v1 原始响应，检查 codec / 变体。
// GZ_PROBE=1 go test ./core -run TestZZProbeVideoModelDump -v
func TestZZProbeVideoModelDump(t *testing.T) {
	if os.Getenv("GZ_PROBE") != "1" {
		t.Skip("set GZ_PROBE=1")
	}
	buildAllSources = "true"
	engine, err := newNativeEngine(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()

	catalog, err := engine.nativeCatalog(ctx, nativeInput{Source: sourceHongguo, Page: 1})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := engine.nativeDetail(ctx, catalog.Items[0])
	if err != nil {
		t.Fatal(err)
	}
	chapters := raw.(map[string]any)["chapters"].([]Chapter)
	cfg := hongguoProtocolCurrent()
	identity := cfg.FallbackID
	for index := 0; index < 3 && index < len(chapters); index++ {
		videoID := trimHongguoVideoID(chapters[index].VideoURL)
		body, _ := json.Marshal(map[string]any{
			"biz_param": map[string]any{
				"detail_page_version":       0,
				"device_level":              cfg.PreloadLevel,
				"disable_digg_stat":         false,
				"disable_video_relate_book": false,
				"need_all_video_definition": true,
				"need_mp4_align":            false,
				"use_os_player":             false,
				"use_server_dns":            false,
				"video_platform":            1024,
			},
			"video_id": videoID,
		})
		gz, _ := gzipBytes(body)
		pairs := hongguoPlaybackV5Pairs(cfg, identity)
		signed, err := hongguoPlaybackV5Sign(pairs, time.Now().UnixMilli(), gz, true, cfg.Field21)
		if err != nil {
			t.Fatal(err)
		}
		url := "https://reading.snssdk.com" + cfg.SinglePath + "?" + signed.Query
		request, _ := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(gz))
		request.Header.Set("User-Agent", hongguoPlaybackV5UA)
		request.Header.Set("Accept", "application/json")
		request.Header.Set("Content-Encoding", "gzip")
		for k, v := range signed.Headers {
			if v != "" {
				request.Header.Set(k, v)
			}
		}
		content, status, err := engine.downloader.hongguoPlaybackV5Do(ctx, request, 20*time.Second)
		if err != nil {
			t.Logf("ep%d %s err=%v status=%d", index+1, chapters[index].Title, err, status)
			continue
		}
		file := fmt.Sprintf(`E:\DDDDD\gbuild\probe\out\model-%d.json`, index+1)
		os.WriteFile(file, content, 0o644)
		t.Logf("ep%d 已保存 %d 字节 -> %s", index+1, len(content), file)
	}
}

func trimHongguoVideoID(raw string) string {
	const prefix = "hongguo-cenc://"
	if len(raw) > len(prefix) && raw[:len(prefix)] == prefix {
		return raw[len(prefix):]
	}
	return raw
}
