package core

import (
	"encoding/json"
	"os"
	"testing"
)

// 端到端：走 Dart 侧真实的 JSON 入口（action=seriesSeasons）确认返回结构。
// GZ_LIVE=1 才跑。
func TestZZLiveNativeRequestSeriesSeasons(t *testing.T) {
	if os.Getenv("GZ_LIVE") != "1" {
		t.Skip("设 GZ_LIVE=1 才跑真实联网测试")
	}
	buildAllSources = "true"
	dir := t.TempDir()
	initPayload, _ := json.Marshal(map[string]any{"action": "initialize", "directory": dir})
	if out := NativeRequest(string(initPayload)); out == "" {
		t.Fatal("初始化失败")
	} else {
		t.Logf("initialize=%s", out)
	}
	raw := `{"action":"seriesSeasons","drama":{"id":"hongguo:7703596559572667454","source":"hongguo","sourceId":"7703596559572667454","title":"灵葫仙缘：凡夫问道","episodes":1000}}`
	out := NativeRequest(raw)
	var response struct {
		OK    bool `json:"ok"`
		Data  struct {
			Title string            `json:"title"`
			Items []json.RawMessage `json:"items"`
		} `json:"data"`
		Error string `json:"error"`
	}
	if err := json.Unmarshal([]byte(out), &response); err != nil {
		t.Fatalf("响应不是 JSON：%v / %.200s", err, out)
	}
	if !response.OK {
		t.Fatalf("请求失败：%s", response.Error)
	}
	if len(response.Data.Items) < 2 {
		t.Fatalf("系列多季条目不足：%d（%s）", len(response.Data.Items), out)
	}
	t.Logf("title=%s items=%d head=%.240s", response.Data.Title, len(response.Data.Items), out)
}
