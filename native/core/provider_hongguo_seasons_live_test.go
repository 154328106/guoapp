package core

import (
	"context"
	"os"
	"testing"
	"time"
)

// 真实联网回归：红果「系列多季」货架。GZ_LIVE=1 才跑。
//   GZ_LIVE_SERIES_ID / GZ_LIVE_SERIES_TITLE 可指定剧集，默认用《灵葫仙缘：凡夫问道》。
func TestZZLiveHongguoSeasonShelf(t *testing.T) {
	if os.Getenv("GZ_LIVE") != "1" {
		t.Skip("设 GZ_LIVE=1 才跑真实联网测试")
	}
	buildAllSources = "true"
	engine, err := newNativeEngine(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()

	seriesID := firstNonEmpty(os.Getenv("GZ_LIVE_SERIES_ID"), "7703596559572667454")
	title := firstNonEmpty(os.Getenv("GZ_LIVE_SERIES_TITLE"), "灵葫仙缘：凡夫问道")
	result, err := engine.nativeSeriesSeasons(ctx, nativeDrama{
		ID:       providerDramaID(sourceHongguo, seriesID),
		Source:   sourceHongguo,
		SourceID: seriesID,
		Title:    title,
		Episodes: 1000,
	})
	if err != nil {
		t.Fatalf("系列多季货架失败：%v", err)
	}
	payload, _ := result.(map[string]any)
	items, _ := payload["items"].([]hongguoSeasonRef)
	if len(items) < 2 {
		t.Fatalf("《%s》应至少两季，实际 %d 季", title, len(items))
	}
	var current int
	for _, item := range items {
		if item.Current {
			current++
		}
		if item.Label == "" || item.SeriesID == "" {
			t.Fatalf("货架条目缺少季号或剧集 ID：%+v", item)
		}
		t.Logf("%s（%s）%s，%s，%s", item.Label, item.Title, item.Episodes, item.OnlineDate, item.ReleaseStatus)
	}
	if current != 1 {
		t.Fatalf("货架应恰好有一个当前季标记，实际 %d", current)
	}
}
