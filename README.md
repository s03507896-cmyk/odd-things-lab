# 怪东西研究所 🧪 · Odd Things Lab

**好玩是正事，有用算意外。**

我脑子里经常冒出一些奇怪的念头。比如，电脑每天都在开窗，怎么连个晾照片的阳台都没有？

所以我给它装了一个。这里收着我做的各种小玩意儿，想玩的可以直接下载，想动手的可以拆开看看。

## 001 · 桌面晾衣绳

把今天拍的照片夹到绳子上。拽一下小猫，隔壁的电车和热气球也跟着晃。

[![晾衣绳网页版的实际画面，六张插画挂在海边](preview/clothesline.png)](downloads/PhotoLine-Web.zip?raw=1)

| 想怎么玩 | 下载 | 打开方法 |
| --- | --- | --- |
| 先玩一会儿，存张明信片 | [离线网页版](downloads/PhotoLine-Web.zip?raw=1) | 解压后用浏览器打开「晾照片.html」 |
| 把照片挂在 Mac 桌面上 | [Mac 通用版 1.3](downloads/PhotoLine-Mac-1.3.zip?raw=1) | macOS 13 及以上。解压后把应用拖到「应用程序」 |
| 在 Windows 桌面试用 | [Windows x64 体验版](downloads/PhotoLine-Windows-x64-preview.zip?raw=1) | 面向 Windows 10 / 11，解压后打开 PhotoLine.exe。**尚未在 Windows 真机上验证** |

桌面版只在本机记住缩略图和顺序。网页版关闭或刷新后会重置。三个版本都无需账号，照片不会由这个小玩具上传。建议保留自己的原图。

Mac 包包含 Apple 芯片和 Intel 两种架构，Intel 机型待实测。Mac 版使用本地签名，未做开发者发行签名和公证。Windows 体验版未签名。系统可能拦截，遇到安全提示请先核实来源，或直接选网页版。可查看 [Apple 的说明](https://support.apple.com/zh-cn/102445) 和[下载包校验值](downloads/SHA256SUMS.txt)。

### 三个小动作

- **只留一张在桌上。** 左右拖动红钉，或者右键选「只看 1 张」。其他照片会藏起来，拉长绳子就能看到。桌面版始终保持一排。
- **换个位置。** 按住 Shift 拖红钉缩放相纸。按住 Mac 的 Option 或 Windows 的 Alt 拖动整排。双击换一张，右键可以换整组、改顺序、翻照片或退出。
- **存进手帐。** 网页版点「换照片」，从「调一调」里选一张、两张或全部，点最右边的下载图标。保存的是一张没有按钮的 PNG 明信片。

![网页版实际导出的无按钮明信片](preview/postcard.png)

### 拆开看看它怎么动

在[网页版源码](works/photo-clothesline/index.html)里搜索 `physics`。每张照片绕着夹子转，松手后往原来的角度摆回去。每次摆动都会损失一点速度，最后自然停下。绳子上每个夹子的高度还受左右两个邻居影响，所以轻轻往下拉，旁边的相纸也跟着动。

想把海风改成微风？在离线网页文件里搜索 `3.1+(i%5)*.29`，把 `3.1` 改成 `1.5`。保存后重新打开，点「吹阵风」就能对比。系统开启「减少动态效果」时，页面会优先用轻风。

还有一个容易踩的坑。**相册里有几张照片**和**绳子上此刻显示几张**要分开存。收短时，程序只取出当前放得下的那部分照片来画，完整相册还在，顺序也保留着。

<details>
<summary>本地构建与测试</summary>

下载仓库后，用浏览器打开根目录的 `index.html` 进入合集。想直接改晾衣绳就打开 `works/photo-clothesline/index.html`，无需启动服务器。

**Mac** 需要 Xcode 命令行工具和支持两种架构的 macOS SDK。在仓库根目录运行

```sh
/bin/zsh works/photo-clothesline/macos/build.command
```

应用会生成在 `works/photo-clothesline/build`。窗口和菜单用 Swift 编写，透明窗口内显示同一份网页。自选照片和排列保存在本机。右键选「恢复示例并清除照片记录」可清除应用保存的记录。

**Windows** 使用 Python 3.9+ 和 Zig 0.13.0，确保 `zig` 在 PATH 中，或将环境变量 `ZIG` 指向它。运行

```sh
python works/photo-clothesline/windows/build.py
```

生成文件在 `works/photo-clothesline/build/windows/PhotoLine.exe`。使用 Win32 和 GDI+ 绘制透明窗口，12 张示例图和图标嵌在程序中。保存文件为 `%LOCALAPPDATA%\OddThingsLab\PhotoLine\album-v1.bin`。体验版已检查编译产物、图标、示例图和独立排版逻辑，窗口交互和重启恢复待 Windows 实机检查。

在装有 C++17 编译器的 macOS 或 Linux 上，可以单独运行排版与摆动测试

```sh
c++ -std=c++17 -O2 works/photo-clothesline/windows/test.cpp -o /tmp/photoline-test
/tmp/photoline-test
```

</details>
