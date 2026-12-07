# 红果取流参考实现快照（iDuanJu）

这里是从 [`my-name-is-alan/iDuanJu`](https://github.com/my-name-is-alan/iDuanJu) 的
`STV/Providers/Hongguo/` 与 `STVTests/` 拉取的 Swift 源码快照（2026-11-25），
只作协议移植时的对照参考，**不参与本项目的构建**（Go 工具链会跳过非 `.go` 文件）。

| 文件 | 用途 | 对应的 Go 实现 |
| --- | --- | --- |
| `HGCurrentPlayer.swift` | 播放签名主体（`signPlaybackV5` / `hashF13V5` / `medusaV5`，以及旧的 `sign`/field-25 方言） | `native/core/provider_hongguo_playback_v5.go`（V5）与 `provider_hongguo_current.go`（旧方言） |
| `HGPlayerSign.swift` | 签名原语（`expandWords` / `mixRounds` / `sumMD5` / `xmxor` / `keyHash` / `getIV`） | 同上，函数名前缀 `hongguoPlaybackV5*` |
| `HGCurrentProfile.swift` | 3428 字节常量表（material / header / boxes / factorIV / factorTable / padding） | `native/core/provider_hongguo_current_profile.go` |
| `HGProtocolConfig.swift` | 可取流协议参数（field21 / appQuery / hosts / path / 基准设备）与内置默认值 | `native/core/provider_hongguo_protocol.go` |
| `HongguoClient.swift` | 取流编排：`resolveFresh` → `resolvePreloadV5` → `resolveVideoTabV5` → 网页兜底 | `native/core/provider_hongguo.go` 的 `resolveHongguoMedia` 链 |
| `HGDevice.swift` / `HGPlayerDevice.swift` | 设备注册与自铸设备 | `provider_hongguo_current.go`（身份注册）、`provider_hongguo_device.go` |
| `HGStreamExtras.swift` | `key_seed` / `fallback_api` 编码协商 | `provider_hongguo_media_extras.go` |
| `HGDanmaku.swift` | 弹幕签名（X-Gorgon / Ladon / Argus 旧方言，未变） | `provider_hongguo_comment_sign.go` |
| `HGCurrentPlayerTests.swift` | **`testPlaybackV5GoldenVector`**：固定输入 → 固定 query / x-helios / x-medusa | `provider_hongguo_playback_v5_test.go` 逐字节对齐 |
| `HGProtocolConfigTests.swift` | 协议配置解析校验 | `provider_hongguo_playback_v5_test.go` 的 `TestHongguoPreloadBodyShape` |

## 许可

上游项目以 GPL-3.0 发布（与本项目一致）；`HGCurrentPlayer.transform` 另有 Apache-2.0 出处说明，
见上游 `STV/Resources/Licenses/HGCurrentPlayer-NOTICE.md`。

移植约定：常量表与变换**一个字节都不要改**——它们是线上协议数据，改错就会变成 HTTP 200 + 空包。
每改一次签名相关代码，先跑 `go test ./core -run TestHongguoPlaybackV5GoldenVector`，
过了再跑联网回归 `GZ_LIVE=1 go test ./core -run TestZZLiveHongguoPlaybackV5Only -v`。

## 2026-12-08 快照更新（协议 v4 / 7.4.7.32 / field21=369）

已用上游 my-name-is-alan/iDuanJu@fd3052f（12-04「播放协议 v4 (74732)」）刷新本目录里的
HGProtocolConfig.swift、HGCurrentPlayer.swift、HGStreamExtras.swift，并补入拆分后的
HongguoClient+PlaybackResolve.swift（取流）、HongguoClient+SeriesAndWeb.swift（系列多季 / 网页详情）
以及可远程下发的 configs/hongguo-protocol.json。

- 协议参数不再写死在代码里：客户端会读 configs/hongguo-protocol.json，把 field21、appQuery、
  preload/tab 的 host/路径/device_level 与基准设备身份都做成可下发项；
  **以后上游再改这些值，先看这个 JSON 有没有更新**，签名算法本身基本不动。
- 现行取流顺序：ideo_model/v1 单集（eading.snssdk.com 优先）→ multi_video_model/preload/v1
  （dr_scene=preload、device_level=4）→ ideo_tab/multi_video_model/v1（GET，b/hl/lf）。
- 系列多季：上游 App 里每一季是独立 series_id（标题带「第二季」），
  上游的货架由「详情内联 relate 列表 + plan/v?scene=10&stick_ids= + 按标题搜索归组」三路合并，
  本项目 
ative/core/provider_hongguo_seasons.go 走的是标题搜索归组 + 详情补集数/上线日期。

## 已知：换集后「播一下就停住」

现象：预开下一集后连刷，偶尔切到某一集播 1 秒画面就不动，日志里没有任何 [Play] 报错；换走再换回来（重新 open）就恢复。
定位方向：播放器只有一个实例在播但没有进度 → 不是取流失败，而是播放器生命周期被插队（open 与 stop 竞争）。
本项目处理：同一播放器的 open / stop 排队（provider 层无关），另加「在播但 5 秒无进度」的自愈重开与日志。


（2026-12-08 03:2x 记录：GitHub Actions 出现 startup_failure，iOS 预览包重跑中。）


（再次触发 iOS 预览：03:41）

