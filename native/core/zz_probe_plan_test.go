package core

import (
	"context"
	"os"
	"testing"
	"time"
)

// 临时探测：走真实 resolve，看 plan 里的清晰度 / 解密密钥 / 过期时间。
// GZ_PROBE=1 go test ./core -run TestZZProbeResolvePlan -v
func TestZZProbeResolvePlan(t *testing.T) {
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
	detail, err := engine.nativeDetail(ctx, catalog.Items[0])
	if err != nil {
		t.Fatal(err)
	}
	chapters := detail.(map[string]any)["chapters"].([]Chapter)
	drama := detail.(map[string]any)["drama"].(nativeDrama)
	t.Logf("剧：%s（%d 集）", drama.Title, len(chapters))

	for index := 0; index < 3 && index < len(chapters); index++ {
		plan, err := engine.nativeResolve(ctx, nativeInput{
			Drama: drama, Chapter: chapters[index], Index: index + 1,
		})
		if err != nil {
			t.Logf("第 %d 集 resolve 失败：%v", index+1, err)
			continue
		}
		t.Logf("第 %d 集 plan: quality=%d 有密钥=%v keyLen=%d 过期=%d url=%.70s",
			index+1, plan.Quality, plan.Key != "", len(plan.Key), plan.ExpiresAt, plan.URL)
	}
}
