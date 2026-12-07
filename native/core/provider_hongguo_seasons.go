package core

// 红果「系列多季」：把同一部剧的多个季（第N季 / 第N部）聚合成一个货架，
// 供详情页展示「系列多季 共N季」卡片并可左右切换。
//
// 数据来源（按可靠性排序）：
//  1. 用剧名去掉季后缀后的主标题做一次 App 搜索，按 hongguoSearchSeason 归组（主路径：
//     上游 App 里每一季都是独立 series_id，标题带「第二季」）；
//  2. 每一季再补一次详情接口，拿到准确集数、上线日期与封面；
//  3. 不足两季时不展示。

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"sort"
	"strings"
	"time"
)

const (
	hongguoSeasonShelfLimit = 12
	hongguoSeasonShelfTTL   = 10 * time.Minute
)

var errHongguoSeasonDetail = errors.New("红果剧集详情不可用")

type hongguoSeasonRef struct {
	SeriesID      string `json:"seriesId"`
	Title         string `json:"title"`
	Cover         string `json:"cover"`
	Season        int    `json:"season"`
	Unit          string `json:"unit"`
	Label         string `json:"label"`
	Episodes      string `json:"episodes"`
	OnlineDate    string `json:"onlineDate"`
	ReleaseStatus string `json:"releaseStatus"`
	Current       bool   `json:"current"`
}

type hongguoSeasonShelfEntry struct {
	Items     []hongguoSeasonRef
	Title     string
	ExpiresAt time.Time
}

// hongguoSeasonText 取第一个非空文本（Drama 的 many 字段是 any 类型）。
func hongguoSeasonText(values ...any) string {
	for _, value := range values {
		if value == nil {
			continue
		}
		if text, ok := value.(string); ok {
			if trimmed := strings.TrimSpace(text); trimmed != "" {
				return trimmed
			}
			continue
		}
		text := strings.TrimSpace(fmt.Sprint(value))
		if text != "" && text != "<nil>" && text != "0" {
			return text
		}
	}
	return ""
}

// hongguoSeasonLabel 生成「第N季」中文标签。
func hongguoSeasonLabel(season int, unit string) string {
	if unit == "" {
		unit = "季"
	}
	return "第" + hongguoSearchChineseSeason(season) + unit
}

// hongguoSeasonDate 把时间戳或已格式化日期统一成「01-02」。
func hongguoSeasonDate(raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	if date := providerTimestampDate(raw); date != "" {
		if len(date) >= 10 {
			return date[5:10]
		}
		return date
	}
	if len(raw) >= 10 {
		if _, err := time.Parse("2006-01-02", raw[:10]); err == nil {
			return raw[5:10]
		}
	}
	return raw
}

// hongguoSeasonFromDetail 把详情 video_data 映射成货架条目。
func hongguoSeasonFromDetail(seriesID string, detail map[string]any, unit string, current bool) (hongguoSeasonRef, bool) {
	if len(detail) == 0 {
		return hongguoSeasonRef{}, false
	}
	title := firstNonEmpty(mapString(detail, "series_title", "series_name", "title"))
	if title == "" {
		return hongguoSeasonRef{}, false
	}
	_, season, detailUnit, _ := hongguoSearchSeason(title)
	if season == 0 {
		season, detailUnit = 1, unit
	}
	if detailUnit == "" {
		detailUnit = unit
	}
	ref := hongguoSeasonRef{
		SeriesID:      seriesID,
		Title:         title,
		Cover:         mapString(detail, "series_cover", "cover"),
		Season:        season,
		Unit:          detailUnit,
		Label:         hongguoSeasonLabel(season, detailUnit),
		Episodes:      mapString(detail, "episode_cnt"),
		OnlineDate:    hongguoSeasonDate(firstNonEmpty(mapString(detail, "first_visible_time"), mapString(detail, "create_time"))),
		ReleaseStatus: releaseStatusFromRemark(mapString(detail, "episode_right_text")),
		Current:       current,
	}
	if mapString(detail, "series_status") == "1" {
		ref.ReleaseStatus = "finished"
	} else if mapString(detail, "series_status") == "0" {
		ref.ReleaseStatus = "ongoing"
	}
	return ref, true
}

// hongguoSeasonCandidates 用主标题搜索，挑出主标题与单位都一致的季。
func (downloader *Downloader) hongguoSeasonCandidates(ctx context.Context, base, unit string) []Drama {
	key := hongguoSearchText(base)
	seen := map[string]bool{}
	var out []Drama
	for _, keyword := range []string{base, base + "第二季", base + "第2季"} {
		if keyword == "" {
			continue
		}
		dramas, err := downloader.fetchHongguoSearchNames(ctx, keyword)
		if err != nil {
			if ctx.Err() != nil {
				return out
			}
			continue
		}
		for _, drama := range dramas {
			if drama.SourceID == "" || seen[drama.SourceID] {
				continue
			}
			title := drama.DisplayTitle()
			titleBase, season, titleUnit, _ := hongguoSearchSeason(title)
			if season == 0 {
				titleBase, titleUnit = title, unit
			}
			if hongguoSearchText(titleBase) != key || titleUnit != unit {
				continue
			}
			seen[drama.SourceID] = true
			out = append(out, drama)
		}
		if len(out) >= hongguoSeasonShelfLimit {
			break
		}
	}
	return out
}

// hongguoSeasonShelf 组装「系列多季」货架；不足两季时返回空表示不需要展示。
func (downloader *Downloader) hongguoSeasonShelf(ctx context.Context, anchor Drama) ([]hongguoSeasonRef, string, error) {
	if anchor.Source != sourceHongguo {
		return nil, "", nil
	}
	seriesID := anchor.SourceID
	if seriesID == "" {
		if _, id, ok := splitProviderDramaID(anchor.ID); ok {
			seriesID = id
		}
	}
	if !hongguoNumericID.MatchString(seriesID) {
		return nil, "", nil
	}
	client := downloader.hongguoClient()
	client.mu.Lock()
	if cached, found := client.seasonShelves[seriesID]; found && time.Now().Before(cached.ExpiresAt) {
		client.mu.Unlock()
		return cached.Items, cached.Title, nil
	}
	client.mu.Unlock()

	title := anchor.DisplayTitle()
	base, season, unit, _ := hongguoSearchSeason(title)
	if season == 0 {
		base, unit = title, "季"
	}
	if base == "" {
		return nil, "", nil
	}
	if unit == "" {
		unit = "季"
	}

	refs := map[string]hongguoSeasonRef{}
	var order []string
	add := func(ref hongguoSeasonRef) {
		if ref.SeriesID == "" {
			return
		}
		if existing, ok := refs[ref.SeriesID]; ok {
			if existing.Episodes == "" && ref.Episodes != "" {
				refs[ref.SeriesID] = ref
			}
			return
		}
		refs[ref.SeriesID] = ref
		order = append(order, ref.SeriesID)
	}

	add(hongguoSeasonRef{
		SeriesID:      seriesID,
		Title:         title,
		Cover:         hongguoSeasonText(anchor.Cover, anchor.CoverURL),
		Season:        season,
		Unit:          unit,
		Label:         hongguoSeasonLabel(season, unit),
		Episodes:      hongguoSeasonText(anchor.TotalEpisode, anchor.EpisodeCount, anchor.Episodes),
		OnlineDate:    hongguoSeasonDate(anchor.OnlineDate),
		ReleaseStatus: anchor.ReleaseStatus,
		Current:       true,
	})

	for _, drama := range downloader.hongguoSeasonCandidates(ctx, base, unit) {
		if ctx.Err() != nil {
			break
		}
		_, dramaSeason, dramaUnit, _ := hongguoSearchSeason(drama.DisplayTitle())
		if dramaSeason == 0 {
			dramaSeason, dramaUnit = 1, unit
		}
		add(hongguoSeasonRef{
			SeriesID:      drama.SourceID,
			Title:         drama.DisplayTitle(),
			Cover:         hongguoSeasonText(drama.Cover, drama.CoverURL),
			Season:        dramaSeason,
			Unit:          dramaUnit,
			Label:         hongguoSeasonLabel(dramaSeason, dramaUnit),
			Episodes:      hongguoSeasonText(drama.TotalEpisode, drama.EpisodeCount, drama.Episodes),
			OnlineDate:    hongguoSeasonDate(drama.OnlineDate),
			ReleaseStatus: drama.ReleaseStatus,
		})
		if len(refs) >= hongguoSeasonShelfLimit {
			break
		}
	}

	if len(refs) < 2 {
		client.mu.Lock()
		if client.seasonShelves == nil {
			client.seasonShelves = map[string]hongguoSeasonShelfEntry{}
		}
		client.seasonShelves[seriesID] = hongguoSeasonShelfEntry{ExpiresAt: time.Now().Add(2 * time.Minute)}
		client.mu.Unlock()
		return nil, base, nil
	}

	items := make([]hongguoSeasonRef, 0, len(order))
	for _, id := range order {
		ref := refs[id]
		if detail, err := downloader.hongguoSeasonDetail(ctx, id); err == nil {
			if enriched, ok := hongguoSeasonFromDetail(id, detail, ref.Unit, id == seriesID); ok {
				enriched.Title = firstNonEmpty(enriched.Title, ref.Title)
				enriched.Cover = firstNonEmpty(enriched.Cover, ref.Cover)
				enriched.Episodes = firstNonEmpty(enriched.Episodes, ref.Episodes)
				enriched.OnlineDate = firstNonEmpty(enriched.OnlineDate, ref.OnlineDate)
				enriched.ReleaseStatus = firstNonEmpty(enriched.ReleaseStatus, ref.ReleaseStatus)
				enriched.Current = id == seriesID
				ref = enriched
			}
		}
		items = append(items, ref)
	}

	sort.SliceStable(items, func(left, right int) bool {
		if items[left].Season != items[right].Season {
			return items[left].Season < items[right].Season
		}
		return items[left].Title < items[right].Title
	})

	client.mu.Lock()
	if len(client.seasonShelves) >= 128 {
		client.seasonShelves = map[string]hongguoSeasonShelfEntry{}
	}
	if client.seasonShelves == nil {
		client.seasonShelves = map[string]hongguoSeasonShelfEntry{}
	}
	client.seasonShelves[seriesID] = hongguoSeasonShelfEntry{Items: items, Title: base, ExpiresAt: time.Now().Add(hongguoSeasonShelfTTL)}
	client.mu.Unlock()
	return items, base, nil
}

// hongguoSeasonDetail 取某一季详情接口的 video_data（走 App 详情 5 分钟缓存）。
func (downloader *Downloader) hongguoSeasonDetail(ctx context.Context, seriesID string) (map[string]any, error) {
	result, err := downloader.hongguoAppRequest(ctx, http.MethodPost, "/novel/player/video_detail/v1/", nil, map[string]any{"series_id": seriesID})
	if err != nil {
		return nil, err
	}
	detail := nestedMap(result, "data", "video_data")
	if len(detail) == 0 {
		return nil, errHongguoSeasonDetail
	}
	return detail, nil
}
