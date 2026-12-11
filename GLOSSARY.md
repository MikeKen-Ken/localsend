# PulseDrop

跨平台局域网设备发现与点对点文件、文件夹及文本消息传输应用。

## Language

**PulseDrop**:
本应用对外展示的产品品牌名。
_Avoid_: LocalSend（对外界面与文案中禁用；仅在开源致谢及底层兼容协议标识中保留）

**Device Identity**:
当前设备在局域网广播与界面中呈现的身份信息，包含设备别名（Alias）、头像（Avatar）与可视 IP 后缀编号（Visual ID）。
_Avoid_: User profile, account

**Peer Device**:
局域网或 WebRTC 信令发现的附近可通信对端设备。
_Avoid_: Target host, remote client

**Quick Save**:
接收端自动入库策略，分为关闭（需逐次确认）、仅收藏设备自动接收（Favorites）和全部自动接收（On）三档。
_Avoid_: Auto accept

**Send Mode**:
发送端传输模式，分为单设备直发（Single）、多设备并发（Multiple）和生成本地网页下载链接（Link）三种。
_Avoid_: Transfer type

**Transfer Mini Bar**:
传输进行中退回主页时停靠在底部的悬浮迷你传输状态条，展示实时进度与速率并支持一键恢复进度页。
_Avoid_: Floating widget, notification bar

**Web Share / Web Receive**:
无需对端安装客户端、直接通过浏览器访问本机临时 HTTP 服务完成下载或上传的网页传输会话。
_Avoid_: Cloud transfer
