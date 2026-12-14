<div align="center">

<img src="docs/images/icon.png" width="128" alt="Luma icon">

# Luma 拼音

**一个安静、精致的 macOS 拼音输入法**
**A quiet, refined pinyin input method for macOS**

[中文](#中文) · [English](#english)

<img src="docs/images/lumen-dark.png" width="720" alt="Luma · 光 Lumen">

</div>

---

## 中文

Luma 基于 [librime](https://github.com/rime/librime) 引擎与 [雾凇拼音 rime-ice](https://github.com/iDvel/rime-ice) 词库，界面用 SwiftUI 重新设计：候选栏上方显示带声调的拼音，选中项平滑滑动，翻页、出现与消失都有细致的动效，并完整适配深色与浅色模式。

### 光 Lumen

磨砂玻璃材质，跟随背后页面的明暗；选中的词下面亮起一团柔光。按 Shift 切换中 / 英时，这团光在「中」与「A」之间滑过。

| 深色 | 浅色 |
|---|---|
| <img src="docs/images/lumen-dark.png" width="360"> | <img src="docs/images/lumen-light.png" width="360"> |
| <img src="docs/images/toast-dark.png" width="360"> | <img src="docs/images/toast-light.png" width="360"> |

**光效**：在输入法菜单或「偏好设置 → 外观」中选择，默认「无」。选中词下的那团光就是光源：光在玻璃里围绕它晕开，玻璃边缘只在光照到的地方亮起，选中项移动时光随之缓缓跟过去。**柔光**随日夜而变——白天是清透温润的**鹅黄日光**，夜晚是静谧澄澈的**银蓝月光**；**流光**是几团柔和的极光色在玻璃里缓缓漂移，所有颜色在 OKLCH 空间亮度一致，在深色界面饱满绽放、在浅色界面自然隐退回素净白玻璃。流光只在候选栏显示时流动，开启「减弱动态效果」时静止，开启「减少明亮效果」时只留被照亮的那段边缘。

| 柔光 · 日光（浅色） | 柔光 · 月光（深色） | 流光（深色） |
|---|---|---|
| <img src="docs/images/glow-soft-light.png" width="240"> | <img src="docs/images/glow-soft-dark.png" width="240"> | <img src="docs/images/glow-flow-dark.png" width="240"> |

支持**横排**与**竖排**两种候选布局（在「偏好设置 → 外观」中切换），支持鼠标悬停反馈与点击翻页：

<img src="docs/images/vertical-dark.png" width="460" alt="竖排候选示例">

### 系统要求

- macOS 14 Sonoma 或更新版本（Liquid Glass 效果需要 macOS 26）
- Apple 芯片或 Intel Mac 均可

### 安装

**方法一：一行命令（推荐）**

打开「终端」，粘贴并回车：

```bash
curl -fsSL https://raw.githubusercontent.com/fancyecho/LumsIME/main/scripts/get.sh | zsh
```

**方法二：手动下载**

1. 在 [Releases](https://github.com/fancyecho/LumsIME/releases/latest) 下载 `LumaIME.zip` 并解压。
2. 把 `LumaIME.app` 移到 `~/Library/Input Methods/`（在访达中按 ⇧⌘G 输入该路径）。
3. 由于应用未经 Apple 公证，需要在终端执行一次：
   ```bash
   xattr -dr com.apple.quarantine ~/Library/Input\ Methods/LumaIME.app
   ```
4. 注销并重新登录（或重启）。

**启用输入法**

系统设置 → 键盘 → 文本输入 → 编辑… → 左下角 ＋ → 简体中文 → **Luma 拼音** → 添加。

> 手动安装后首次使用需要约半分钟编译词库，期间暂时没有候选。如果切换到 Luma 后完全没有反应，请注销再登录一次。

### 使用

| 按键 | 作用 |
|---|---|
| 空格 / 数字键 | 上屏候选（自适应 `menu/page_size` 配置） |
| ← →（竖排为 ↑ ↓） | 移动选中项 |
| `-` `=` 或 ⇞ ⇟ / 点击翻页箭头 | 翻页 |
| Shift | 中 / 英切换（正在输入的拼音会直接上屏为英文） |
| Esc | 取消输入 |
| 鼠标悬停 / 点击 | 预览与选择候选 |

输入法菜单精简保留了最高频操作（**光效**、**智能纠错**、**AI 辅助**、**偏好设置…**、**重新部署**、**检查更新…**）；其余外观、输入、AI 与隐私（含**按应用排除列表**）选项统一收纳在原生多标签的**偏好设置**窗口中，并随系统语言自动切换中文 / English 界面。

「偏好设置 → 输入」里可以改**每页候选数**、关掉**中文标点**、指定**默认英文的应用**（比如终端，新的输入框从英文开始）；进入一个和上一个输入框中英状态不同的输入框时，光标处会闪一下「中 / A」。「偏好设置 → 技巧」列出了所有按键和候选上各种标记的意思。配置文件写错导致部署失败时，Luma 会弹出提示，菜单里也会出现「部署失败 · 打开配置目录」。

### 自定义

配置与用户词库在 `~/Library/Luma/`。每页候选数可以直接在偏好设置里改；也可以手动修改 `default.custom.yaml`：

```yaml
patch:
  schema_list:
    - schema: rime_ice
  menu/page_size: 7
```

保存后在菜单中选择「重新部署」。更多选项可参考 [雾凇拼音文档](https://dvel.me/posts/rime-ice/) 与 [Rime 定制指南](https://github.com/rime/home/wiki/CustomizationGuide)。

### 智能纠错

打字快时常见的手误，Luma 会认出你真正想打的词：

| 手误类型 | 例子 |
|---|---|
| 字母颠倒 | `mieyou` → 没有，`zemneban` → 怎么办 |
| 相邻键误触 | `zhidap` → 知道，`huanyimg` → 欢迎 |
| 重复按键 | `shuurfa` → 输入法，`keyii` → 可以 |
| 漏打字母 | `zhonguo` → 中国，`gonzuo` → 工作 |
| 平翘舌 | `wozidaole` → 我知道了 |
| 前后鼻音 | `minbai` → 明白，`dendai` → 等待 |

整句也一样：`womieyoushijian` → 我没有时间，`jintiantianqizhenhoa` → 今天天气真好。

<img src="docs/images/typo-lumen-dark.png" width="560" alt="纠错示例">

纠错后的候选右上角有一个小圆点，上方拼音中被纠正的音节会以强调色显示。

它不会打扰正常输入：**如果你打出的拼音本身就是一个词，这个词永远排第一**（比如 `nihai` 仍是「你还」）；纠错只在你打的拼音拼不出像样的词时才上前，否则排在后面供你选择。

实测（`scripts/eval_typo.sh`）：在 1,914 个拼写正确的单字和词语上，开启纠错后首选 0 变化（300 个双词短语中 1 个）；在 720 个随机手误上，颠倒 91%、重复 78%、相邻键 66% 直接排第一，各类手误 82–100% 出现在前三页。漏字母和前后鼻音的手误常常本身就是另一个词（如 `zhanli` 是「站立」），这时会尊重你打出的词。

可以在输入法菜单中随时关闭「智能纠错」，立即生效。

### 更会组句

日常打字最常错的不是生僻词，而是虚词：「我们开个会**把**」「下周**在**讨论」「这个**家个**太贵了」。Luma 用三样东西来解决：

- **语法模型**：[万象语法模型](https://github.com/amzxyz/rime-wanxiang-data)（约 390 MB）告诉 Rime 哪些词常在一起出现，于是「开个会」后面是「吧」，「价格」不会被拆成「家个」。它太大，没有放进安装包：装好后 Luma 会在后台下载一次，核对 SHA-256，然后自动启用；下载进度在输入法菜单的「语法模型」里。自动下载只走非计费网络（开着低数据模式时也会等），中断了会接着下，失败后隔一段时间再试；在偏好设置里点「立即下载」可以马上开始。下载完之前照常能用，只是没有模型。不想要可以在菜单里关掉，会同时删除这个文件。
- **聊天常用语**：雾凇的词频来自书面语料，「马上到」「你别着急」这类聊天天天打的话词频很低，所以简拼 `msd` 先出「陌生的」。Luma 给几百条常用语抬了词频（`Support/rime/luma_chat.txt`），`mtj` 现在先出「明天见」。
- **虚词规则**：句末的「把」改成「吧」，句末的「以下」改成「一下」，「需要 / 能不能 / 下周……」和动词之间的「在」改成「再」。规则窄到几乎不会错；改过的句子排第一，原句紧跟在后面。

实测（`scripts/eval_daily.sh`，411 个日常短句的全拼）：首选正确从 88.1% 提高到 94.9%；聊天简拼的首选从 40% 提高到 65%；每次按键平均多花约 6 毫秒。测试集里有一组在调参之后才写的新句子（`tests/daily/fresh.txt`），在这组上从 83.3% 提高到 86.4%，提高得没那么多。另外，Rime 会记住你选过的整句，同一句话改过一次就会记住。

### 光点、彩蛋与小猫

- **透镜放大**：选中项的那团光像一枚透镜，把它下面的词放大一点，其余的往后退一点；方向键移动时，放大跟着透镜一起滑过去，离开的词缩回，到达的词鼓起。按空格上屏的就是被放大的那个。确认之后，透镜化作一滴玻璃：水滴按弹簧鼓起，把词托向你，词的中间鼓起、笔画像隔着一滴水那样弯过去，它的序号随之退下；十分之一秒后水滴破开，词再鼓一下就消失，同时一圈涟漪从它那里荡开，扫过其余候选词，每个词在波峰经过时弯一下、随后被波带着往外溶解，玻璃和光在后面淡去（Metal 着色器，`Support/Shaders.metal`；按候选框自己的逐帧时钟走，上屏那一刻主线程忙也不会跳帧）。只改变绘制，不改变排版，旁边的词不会被挤动。
- **看得见的改字**：后面的拼音让前面已经显示的字改对时（「这个家」打到 g 变成「这个价格」），旧字柔和虚化上浮，新字以镜头拉焦（focus-pull）般浮现到位，背后伴随一道跟随当前光效色彩的柔光淡去。
- **上屏光点**：上屏时，选中框里的光收成一颗光点，沿弧线飞进光标，光标亮一下，再有一道光从光标往回扫过刚写的这句话，然后淡去。开了流光时，光点取那一刻流光的颜色，否则用系统强调色。连续上屏时每一颗都会播完。可在「偏好设置 → 外观」关闭。
- **彩蛋**：「生日快乐」撒彩纸，「晚安」升起月亮，「爱你」飘出爱心，「加油」脉冲两下，「哈哈哈」光点蹦三下，「谢谢」冒出星光。每种每天最多一次。可在「偏好设置 → 外观」关闭；关掉光点时彩蛋照样播放。
- **小猫**：图标里那只猫从候选框右下边缘探出头，轮廓带有一丝跟随当前玻璃光效的边缘反光。停顿后再打字时才冒出来；静止时零帧率省电，仅在眨眼、抖耳朵、AI 思考或表情变化时刷新。可在「偏好设置 → 外观」关闭。

开启「减弱动态效果」时，以上动效全部停止。

### 接字习惯

Rime 会记住同一个读音你常选哪个词。Luma 再多记一层：你在某个词后面常接哪个词。比如在「研究」后面两次选了「试验」，下次在「研究」后面打 shiyan，「试验」就排第一；在「科学」后面仍是「实验」。不需要 AI，也不联网，记录保存在本机 `~/Library/Luma/habits.json`。可以在输入法菜单的「接字习惯」中关闭。

### AI 辅助（可选）

词库跟不上的新词——网络流行语、专业术语、产品和人名——可以交给大语言模型推测。打字停顿约 0.3 秒后，Luma 把正在输入的拼音、本地候选和光标前的上文发给所选模型；模型最多给出 3 个读法，读音相近时也不会只剩一个。请求在后台进行，不会让打字等待，拼音变了就丢弃过时的回复。

**候选不会跳。** 回复到达时，候选框里已经显示的词一个都不挪：模型的读法（最多 3 个）一起排在候选条最右端，用竖线隔开，编号固定是 **8、9、0**（每页 7 个候选，所以不会和前面冲突；改了每页候选数就用剩下的数字键），Tab 也能上屏第一个；已经排在前三位的读法不重复显示，只在原处加上 ✦。等待回复时，那里有一个闪烁的 ✦。用方向键选词或翻页后，这一批候选也不再变动。

**排在第一位的**只由按键那一刻已经知道的事决定，依次是：你以前为这段拼音选过的 AI 候选（前面没有上文时）、你的接字习惯、同样上文下已经问过的模型首选——当 Rime 的第一位只是临时拼凑的词组（比如把 daishuyuzishi 拼成「带属于姿势」），或者模型根据上文判断它有把握时——否则是 Rime 自己的第一位。所以第一次遇到「代数余子式」要按 8，选过一次以后它就直接排第一。排第一的候选会被选中，空格直接上屏。

**参考上文**：知道你前面写了什么，模型能分清「理论上可行，但还缺少 shijian」里的「实践」和「明天没 shijian」里的「时间」，一两个字的词也能猜，所以有上文时一个音节就会询问。上文优先从当前应用的文档里读取光标前最多 40 个字；读不到时（部分 Electron 应用、终端）用 Luma 自己记下的文字，并在切换输入框、按方向键 / Home / End / Tab、使用 ⌘ 或 ⌃ 快捷键、停顿超过 3 分钟后清空。可以在「AI 设置…」中关闭「参考上文」。

你选中过的 AI 候选会记在本机（`~/Library/Luma/ai_memory.json`）；前面没有上文时直接排第一，不再联网，有上文时作为提示交给模型；改选别的词会让它逐渐淡出。

默认关闭。在输入法菜单中选择「AI 设置…」：打开开关，选择模型（默认 DeepSeek V4.1 Flash，即 `deepseek-flash`；也可以填任意兼容 OpenAI 接口的服务），填入 API Key 并测试连接。开启后，正在输入的拼音、本地候选，以及开启「参考上文」时光标前最多 40 个字，会发送给该服务。

### 更新

Luma 每天会在后台检查一次 [GitHub Releases](https://github.com/fancyecho/LumsIME/releases)，发现新版本时弹出一个小窗口，不会打断输入。也可以随时在输入法菜单中选择「检查更新…」，或关闭「自动检查更新」。

更新时会下载新版本，核对 SHA-256 和发布签名，在后台编译好词库后再替换应用，期间可以照常打字；你的配置与个人词库不受影响。新版本会在你下次打字时启动。

> 0.1.0 没有内置更新器，请用上面的一行命令重新安装一次，之后就能自动更新了。

### 卸载

```bash
curl -fsSL https://raw.githubusercontent.com/fancyecho/LumsIME/main/scripts/uninstall.sh | zsh
```

然后在「系统设置 → 键盘 → 文本输入」中移除 Luma 拼音。个人词库会保留在 `~/Library/Luma`；把命令末尾的 `zsh` 换成 `zsh -s -- --purge` 可一并删除。

### 从源码构建

只需要 Xcode Command Line Tools（`xcode-select --install`）：

```bash
git clone https://github.com/fancyecho/LumsIME.git && cd LumsIME
./scripts/build.sh      # 构建 build/LumaIME.app（Universal）
./scripts/install.sh    # 安装到 ~/Library/Input Methods 并编译词库
```

不安装也能预览界面：

```bash
build/LumaIME.app/Contents/MacOS/LumaIME --playground   # 可直接打字的窗口
build/LumaIME.app/Contents/MacOS/LumaIME --demo         # 自动演示
```

---

## English

Luma is built on the [librime](https://github.com/rime/librime) engine with the [rime-ice](https://github.com/iDvel/rime-ice) dictionaries, wrapped in a SwiftUI interface designed from scratch: tone-marked pinyin above the candidates, a selection that glides between words, considered motion for paging and appearing, and careful dark and light variants.

### 光 Lumen

Frosted glass that takes its tone from the page behind it, with a soft light under the chosen word. When Shift switches between Chinese and English, the light glides between 中 and A.

| Dark | Light |
|---|---|
| <img src="docs/images/lumen-dark.png" width="360"> | <img src="docs/images/lumen-light.png" width="360"> |
| <img src="docs/images/toast-dark.png" width="360"> | <img src="docs/images/toast-light.png" width="360"> |

**Glow**: choose it under 光效 in the input menu; it's off by default. The light under the chosen word is the source: it pools in the glass around it, the edge lights up only where the light falls, and the light drifts after the selection as it moves. **柔光 Soft** is a single colour, the accent colour from System Settings → Appearance. **流光 Flow** is a few soft pools of colour drifting through the glass, every hue at the same brightness so nothing flares. Flow moves only while the candidates are showing, holds still under Reduce Motion, and keeps just the lit part of the edge under Reduce Bright Effects.

| Soft | Flow |
|---|---|
| <img src="docs/images/glow-soft-dark.png" width="360"> | <img src="docs/images/glow-flow-dark.png" width="360"> |

### Requirements

- macOS 14 Sonoma or later (Liquid Glass needs macOS 26)
- Apple silicon or Intel

### Install

**Option 1: one command (recommended)**

Open Terminal and run:

```bash
curl -fsSL https://raw.githubusercontent.com/fancyecho/LumsIME/main/scripts/get.sh | zsh
```

**Option 2: manual download**

1. Download `LumaIME.zip` from [Releases](https://github.com/fancyecho/LumsIME/releases/latest) and unzip it.
2. Move `LumaIME.app` into `~/Library/Input Methods/` (in Finder, press ⇧⌘G and paste the path).
3. The app isn't notarized by Apple, so run this once in Terminal:
   ```bash
   xattr -dr com.apple.quarantine ~/Library/Input\ Methods/LumaIME.app
   ```
4. Log out and back in (or restart).

**Turn it on**

System Settings → Keyboard → Text Input → Edit… → ＋ (bottom left) → Chinese, Simplified → **Luma 拼音** → Add.

> After a manual install, the first use spends about half a minute compiling dictionaries, so candidates may not appear right away. If switching to Luma does nothing at all, log out and back in once.

### Usage

| Key | Action |
|---|---|
| Space / 1–7 | Commit a candidate |
| ← → | Move the selection |
| `-` `=` or Page Up / Down | Change page |
| Shift | Toggle Chinese / English (pending pinyin is committed as typed) |
| Esc | Cancel |
| Click | Pick a candidate |

The input menu keeps the everyday items (**光效 Glow**, **智能纠错 Typo Correction**, **AI 辅助 AI Assist**, **偏好设置… Preferences…**, **重新部署 Redeploy** and **检查更新… Check for Updates…**); everything else, appearance, input, AI and privacy (including the per-app exclusion list), lives in the tabbed **Preferences** window, in Chinese or English to match the system.

Under Preferences → Input you can set the **candidates per page**, turn off **Chinese punctuation**, and pick **apps that start in English** (a terminal, say: new fields there begin in English). Moving into a field that isn't in the same mode as the last one flashes 中 / A at the caret. Preferences → Tips lists every key and what the marks on candidates mean. When a mistake in a config file makes deploying fail, Luma says so, and the menu shows Deploy Failed · Open Config Folder.

### Customize

Config and your learned words live in `~/Library/Luma/`. The page size can be set in Preferences, or by hand in `default.custom.yaml`:

```yaml
patch:
  schema_list:
    - schema: rime_ice
  menu/page_size: 7
```

Then choose Redeploy from the menu. See the [rime-ice docs](https://dvel.me/posts/rime-ice/) and the [Rime customization guide](https://github.com/rime/home/wiki/CustomizationGuide) for more.

### Typo correction

Luma recognises what you meant through the slips of fast typing:

| Slip | Example |
|---|---|
| Swapped letters | `mieyou` → 没有, `zemneban` → 怎么办 |
| Neighbouring key | `zhidap` → 知道, `huanyimg` → 欢迎 |
| Doubled key | `shuurfa` → 输入法, `keyii` → 可以 |
| Dropped letter | `zhonguo` → 中国, `gonzuo` → 工作 |
| z / zh, c / ch, s / sh | `wozidaole` → 我知道了 |
| -n / -ng | `minbai` → 明白, `dendai` → 等待 |

Whole sentences too: `womieyoushijian` → 我没有时间, `jintiantianqizhenhoa` → 今天天气真好.

A corrected candidate carries a small dot, and the corrected syllables in the pinyin line above take the accent colour.

It stays out of the way: **if what you typed already spells a word, that word always comes first** (`nihai` is still 你还). A correction only leads when your syllables don't make a plausible word; otherwise it waits further down.

Measured with `scripts/eval_typo.sh`: on 1,914 correctly typed syllables and words, turning correction on changed the first candidate for none (and for 1 of 300 two-word phrases). On 720 random typos, 91% of swapped, 78% of doubled and 66% of neighbouring-key slips are fixed in first place, and every kind lands within the first three pages 82–100% of the time. Dropped letters and -n/-ng slips often spell another real word (`zhanli` is 站立), and then the word you typed is respected.

Turn it off any time with 智能纠错 (Typo Correction) in the input menu; it takes effect immediately.

### Better sentences

The everyday mistakes aren't rare words, they're function words: 我们开个会**把** for 吧, 下周**在**讨论 for 再, 这个**家个**太贵了 for 价格. Luma deals with them in three ways:

- **Grammar model**: the [Wanxiang grammar model](https://github.com/amzxyz/rime-wanxiang-data) (about 390 MB) tells Rime which words go together, so 开个会 is followed by 吧 and 价格 isn't split into 家个. It's too big for the download, so after installing, Luma fetches it once in the background, checks its SHA-256 and switches it on; the 语法模型 (Grammar Model) item in the input menu shows the progress. On its own it downloads only over a network that isn't metered or in Low Data Mode, picks up where an interrupted download stopped, and waits a while before trying again after a failure; Download Now in Preferences starts it right away. Typing works as before until then. Switching it off in the menu also deletes the file.
- **Chat phrases**: rime-ice's word frequencies come from written text, where phrases like 马上到 and 你别着急 are rare, so the abbreviation `msd` gave 陌生的 first. Luma raises a few hundred everyday phrases (`Support/rime/luma_chat.txt`); `mtj` now gives 明天见.
- **Function-word rules**: 把 at the end of a clause becomes 吧, 以下 at the end becomes 一下, and 在 between 需要 / 能不能 / 下周 (and the like) and a verb becomes 再. The rules are narrow enough to be almost never wrong; the fixed sentence comes first and the original right after.

Measured with `scripts/eval_daily.sh` on 411 everyday clauses in full pinyin: the right sentence comes first 94.9% of the time, up from 88.1%; chat abbreviations come first 65% of the time, up from 40%; each keystroke takes about 6 ms longer. On a set written after tuning (`tests/daily/fresh.txt`) the gain is smaller, 83.3% to 86.4%. Rime also remembers whole sentences you pick, so a sentence you've fixed once comes out right next time.

### Light, moments and the cat

- **A magnifying lens**: the light under the chosen word works like a lens, magnifying the word beneath it a little while the rest step back; as the arrows move it, the magnification glides along with it, the word it leaves settling back as the one it reaches swells. The magnified word is the one Space takes. Once a word is chosen, the lens turns to a drop of glass: it swells on a spring, lifting the word towards you, its middle bulging and its strokes bending as they would under a drop of water, while its number steps back. A tenth of a second in, the drop bursts: the word swells once more and is gone, and a ripple runs out from it over the other words, each bending as the crest passes and carried off with it as it dissolves, the glass and the light fading behind (Metal shaders, `Support/Shaders.metal`; stepped on the panel's own frame clock, so a busy moment as the word goes in slows it rather than skipping frames). Only the drawing changes, never the layout, so nothing beside it moves.
- **Corrections you can see**: when more pinyin makes Rime set right a character already on screen (这个家 becomes 这个价格 once g is typed), that character turns over into place with a short stroke of the accent fading under it.
- **Landing light**: when a word goes in, the light under it gathers into a bead, arcs into the caret, the caret flares, and a glint runs back along what you just wrote before it fades. With 流光 Flow on, the bead takes the flow's colour of the moment; otherwise the system accent. Words committed in quick succession each play to the end. Turn it off with 上屏光点 (Landing Light) in the input menu.
- **Little moments**: 生日快乐 throws confetti, 晚安 raises a moon, 爱你 floats a heart, 加油 pulses twice, 哈哈哈 makes the light hop, 谢谢 pops sparkles. Each plays at most once a day. Turn them off with 彩蛋 (Little Moments); they still play with the landing light off.
- **The cat**: the cat from the icon peeks up from behind the bar's bottom right edge after a pause in typing. Its eyes follow the chosen word, it blinks and flicks an ear, looks up while AI assist thinks, smiles at 哈哈, dozes at 晚安 and startles at 天哪. Turn it off with 小猫 (Cat).

All of it holds still under Reduce Motion.

### Word habits

Rime remembers which word you usually mean by a reading. Luma adds what came just before: pick 试验 after 研究 twice, and the next time you type shiyan after 研究, 试验 comes first, while after 科学 it's still 实验. No AI and no network; the record stays on your Mac in `~/Library/Luma/habits.json`. Turn it off with 接字习惯 (Word Habits) in the input menu.

### AI assist (optional)

For words a dictionary can't keep up with (new slang, technical terms, product names and people), Luma can ask a language model. After a pause of about 0.3 s in typing, it sends the pinyin being typed, the local candidates and the text before the caret to the model you chose. The model gives up to three readings, so a near-homophone never leaves you with only one. Requests run in the background and never hold up typing, and replies for pinyin you've since changed are dropped.

**Candidates never jump.** When a reply arrives, nothing already on the bar moves: a reading already among the first three candidates just gains a ✦ where it stands, and the model's readings (up to three) join together at the right end of the bar, past a thin divider, always numbered **8, 9 and 0** (a page holds 7 candidates, so they never clash; with another page size they take the digits left over); Tab takes the first too. A pulsing ✦ holds that place while the model thinks. Once you move the highlight or turn the page, the candidates stay put.

**What comes first** is decided only by what's known the moment you press a key, in order: an AI candidate you picked for this pinyin before (when there's no text before the caret), your word habits, the model's first reading, if it was asked before with the same text before the caret, when Rime only assembled its own first choice from pieces (the way daishuyuzishi becomes 带属于姿势) or the model was sure of it from the text before, and otherwise Rime's own first choice. The first entry is highlighted, so Space takes it. So the first time 代数余子式 comes up you press 8; once you have, it comes first.

**Preceding text**: knowing what you wrote before, the model can tell 实践 in "理论上可行，但还缺少 shijian" from 时间 in "明天没 shijian", and guess one- and two-character words too, so with text before the caret a single syllable is enough to ask. Luma reads up to 40 characters before the caret from the app's document; where it can't (some Electron apps, terminals), it uses what it committed itself, and starts over when you move to another field, press an arrow, Home, End or Tab, use a ⌘ or ⌃ shortcut, or pause for more than 3 minutes. Turn off 参考上文 (Use preceding text) in AI 设置… to keep it to the pinyin.

AI candidates you pick are remembered on your Mac (`~/Library/Luma/ai_memory.json`): with no text before the caret they come first without asking the model again; with text before, they go to the model as a hint. Picking something else instead makes them fade.

It's off by default. Choose AI 设置… (AI Settings…) in the input menu to switch it on, pick a model (DeepSeek V4.1 Flash, `deepseek-flash`, by default, or any OpenAI-compatible service), add an API key and test the connection. While it's on, the pinyin being typed, the local candidates and, with 参考上文 on, up to 40 characters before the caret are sent to that service.

### Updates

Once a day Luma quietly checks [GitHub Releases](https://github.com/fancyecho/LumsIME/releases). When there's a new version it shows a small window that doesn't interrupt your typing. You can also choose 检查更新… (Check for Updates…) from the input menu at any time, or turn off 自动检查更新 (Check Automatically).

Updating downloads the new build, verifies its SHA-256 and release signature, compiles its dictionaries on the side and then swaps the app, so you can keep typing throughout; your config and learned words are untouched. The new version starts the next time you type.

> 0.1.0 has no built-in updater: reinstall once with the one-line command above, and later versions update themselves.

### Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/fancyecho/LumsIME/main/scripts/uninstall.sh | zsh
```

Then remove Luma 拼音 under System Settings → Keyboard → Text Input. Your words in `~/Library/Luma` are kept; replace the trailing `zsh` with `zsh -s -- --purge` to remove them too.

### Build from source

Only the Xcode Command Line Tools are needed (`xcode-select --install`):

```bash
git clone https://github.com/fancyecho/LumsIME.git && cd LumsIME
./scripts/build.sh      # → build/LumaIME.app (universal)
./scripts/install.sh    # installs to ~/Library/Input Methods and compiles dictionaries
```

Preview the UI without installing:

```bash
build/LumaIME.app/Contents/MacOS/LumaIME --playground   # a window you can type into
build/LumaIME.app/Contents/MacOS/LumaIME --demo         # an automatic demo
```

`scripts/make_icon.swift` draws the app and menu-bar icons; `scripts/package.sh` makes `dist/LumaIME.zip` and its signature `LumaIME.zip.sig` for a release (`scripts/sign_release.swift`, with the key at `~/.config/luma/release-signing.key`); `scripts/make_shaders.sh` recompiles `Support/Shaders.metal` into the committed `Support/default.metallib` (it needs Xcode's Metal Toolchain; building doesn't); `LumaIME --preview-lens out.png` draws a word taken from a short bar, frame by frame at 60 Hz; `LumaIME --still --film <dir>` films the real panel, frame by frame, as a word is taken; `LumaIME --measure` times the panel frame by frame as it appears, moves its selection and goes away (missed frames, jumps in a fade); `scripts/eval_typo.sh` measures typo correction (recall on generated typos, and what changes for correctly typed input); `scripts/eval_daily.sh` measures everyday sentences and abbreviations on `tests/daily` (`scripts/fetch_model.sh` downloads the grammar model for it first).

| Path | Purpose |
|---|---|
| `Sources/Rime.swift` | librime C API wrapper, data directories |
| `Sources/InputEngine.swift` | Per-session logic: keys → commit / marked text / candidates |
| `Sources/InputController.swift` | `IMKInputController` bridge and input menu |
| `Sources/CandidatePanel.swift` | Floating panel lifecycle, positioning, and animation timers |
| `Sources/CandidateBarView.swift` | Horizontal & vertical candidate bar, hover, clickable paging, toasts |
| `Sources/GlassMaterials.swift` | Adaptive optical ink, frosted glass plate, and additive glow lens |
| `Sources/PanelStyle.swift` | Style tokens, OKLCH spectrum, accessibility & layout types |
| `Sources/Moments.swift` | The landing light, the little moments and the event-driven cat |
| `Sources/Settings.swift` | Settings, tone-marked pinyin header, pre-warmed syllable splitting |
| `Sources/L10n.swift` | Native zh-Hans / en localization helper |
| `Sources/PreferencesWindow.swift` | Unified multi-tab Preferences window and live store |
| `Sources/SelfTests.swift` | Automated unit & regression tests (`--test`, `scripts/test.sh`) |
| `Sources/Updater.swift` | GitHub Releases update check and in-place install |
| `Sources/AIAssist.swift` | AI assist: settings, the chat-completions client, remembered picks |
| `Sources/AISettingsWindow.swift` | The AI assist settings window |
| `Sources/TypingContext.swift` | The text before the caret, and word habits |
| `Support/rime/lua/luma_typo.lua` | Decides where typo corrections go among the candidates |
| `Support/rime/lua/luma_kind.lua` | Tags phrases Rime assembled, so AI suggestions can outrank them |
| `Support/rime/lua/luma_fix.lua` | Function-word rules: 把→吧, 以下→一下, 在→再 |
| `Support/rime/luma.yaml` | Schema additions: the grammar model and its settings, the function-word filter |
| `Support/rime/luma_chat.txt` | Everyday chat phrases; `scripts/make_chat_dict.py` turns them into `luma_chat.dict.yaml` |
| `Sources/GrammarModel.swift` | Downloads, checks and switches on the grammar model |
| `tests/daily/` | Everyday sentences for `eval_daily.sh`; `gen.py` makes `daily.tsv` |
| `scripts/make_typo_schema.py` | Generates the typo-spelling prism and the patch that wires it in |
| `Sources/Playground.swift` | Standalone preview window |
| `design/` | HTML design comps |

---

## License · 许可

Luma is released under the [GNU GPL v3](LICENSE), matching the bundled rime-ice dictionaries.
Bundled components: [librime](https://github.com/rime/librime), [librime-lua](https://github.com/hchunhui/librime-lua), [librime-octagram](https://github.com/lotem/librime-octagram), [librime-predict](https://github.com/rime/librime-predict) (BSD-3-Clause, see `vendor/librime/licenses/`), and [rime-ice](https://github.com/iDvel/rime-ice) (GPL-3.0). The grammar model the app downloads, [wanxiang-lts-zh-hans.gram](https://github.com/amzxyz/rime-wanxiang-data) by amzxyz, is licensed CC BY 4.0.

本项目以 GPL v3 发布。感谢 Rime、雾凇拼音与万象拼音（语法模型，CC BY 4.0）的作者们。
