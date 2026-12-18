// 桌面晾衣绳 · AppKit 管窗口、图钉和本地照片，页面负责排布与摆动。
import AppKit
import WebKit
import ImageIO
import UniformTypeIdentifiers

enum End { case left, right }
let inset: CGFloat = 20
let smallest: CGFloat = 112
let capacity = 48
func limit(_ x:CGFloat, _ lo:CGFloat, _ hi:CGFloat) -> CGFloat { min(max(lo,x),max(lo,hi)) }

struct Stretch {
    let end: End
    let original: NSRect
    let begin: CGFloat
    let space: NSRect
    let scaleFrom: CGFloat?
    // 用按下时的屏幕坐标算位移，左端拖动不会因窗口原点改变而跳动。
    func frame(_ current: CGFloat, height: CGFloat) -> NSRect {
        let dx = (current-begin).rounded()
        var a = original.minX, b = original.maxX
        let least = min(smallest,space.width)
        if end == .left { a = limit(a+dx,space.minX,b-least) }
        else { b = limit(b+dx,a+least,space.maxX) }
        let h = min(height,space.height)
        let y = limit(original.maxY-h,space.minY,space.maxY-h)
        return NSRect(x:a,y:y,width:b-a,height:h)
    }
}

final class PaperView: WKWebView {
    var pins: [CGFloat] = [40]
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        super.resetCursorRects()
        for y in pins {
            for x in [inset,bounds.width-inset] {
                let point = NSPoint(x:x,y:isFlipped ? y : bounds.height-y)
                addCursorRect(NSRect(x:point.x-18,y:point.y-19,width:36,height:38),cursor:.resizeLeftRight)
            }
        }
    }
}

final class LinePanel: NSPanel {
    weak var owner: Toy?
    var stretch: Stretch?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        guard let toy=owner else {super.sendEvent(event);return}
        let p=event.locationInWindow
        let topDown=NSPoint(x:p.x,y:frame.height-p.y)
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            if let view=contentView {
                toy.selectCard(at:topDown)
                NSMenu.popUpContextMenu(toy.menu,with:event,for:view)
                toy.selectCard(at:nil)
            }
            return
        }
        if let grab=stretch, event.type == .leftMouseDragged || event.type == .leftMouseUp {
            let cursor=convertPoint(toScreen:p).x
            let next=grab.frame(cursor,height:frame.height)
            if let initial=grab.scaleFrom, next.width != frame.width {
                let scaled=limit((initial*(next.width-50)/(grab.original.width-50)).rounded(),48,252)
                if scaled != toy.size || toy.auto {
                    toy.size=scaled
                    toy.configure(freeze:true,fit:false)
                }
            }
            if next.width != frame.width {toy.customWidth=true}
            toy.apply(next)
            if event.type == .leftMouseUp {
                stretch=nil
                toy.remember()
                invalidateCursorRects(for:toy.web)
            }
            return
        }
        if event.type == .leftMouseDown {
            stretch=nil
            let moving=event.modifierFlags.contains(.option)
            if !moving, let end=toy.hitPin(at:topDown) {
                stretch=Stretch(end:end,original:frame,begin:convertPoint(toScreen:p).x,space:toy.space,
                    scaleFrom:event.modifierFlags.contains(.shift) ? CGFloat(toy.actual) : nil)
                return
            }
            if moving || toy.onBareRope(topDown) {
                performDrag(with:event)
                toy.adapt()
                return
            }
        }
        super.sendEvent(event)
    }
}

final class Toy: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    let panel = LinePanel(contentRect:NSRect(x:0,y:0,width:858,height:265),
        styleMask:[.borderless,.nonactivatingPanel], backing:.buffered, defer:false)
    var web: PaperView!
    var status: NSStatusItem!
    let menu=NSMenu()
    let defaults=UserDefaults.standard
    let memory=PhotoMemory()
    var loadID=UUID()
    var restoring=true,writing=false,writeIssue=false,readIssue=false,preparing=false,quitting=false
    var systemQuit=false,exitApproved=false,exitTicket:UUID?
    var memoryItem:NSMenuItem!,resetItem:NSMenuItem!,moveItem:NSMenuItem!
    var size:CGFloat=108
    var count=6,shown=6,firstShown=0,focus=0,actual=108,rows=1,lastHeight:CGFloat=265
    var customWidth=false
    var onlyOne:NSMenuItem!,onlyTwo:NSMenuItem!,earlier:NSMenuItem!,later:NSMenuItem!
    var pins:[CGFloat]=[40],centers:[NSPoint]=[]
    var auto=true,hasPhotos=false,canUndo=false,busy=false,picking=false
    var selected:Int?
    let widthBar=NSSlider(),sizeBar=NSSlider()
    let widthValue=NSTextField(labelWithString:""),sizeValue=NSTextField(labelWithString:"")
    var lineTitle:NSMenuItem!,visibility:NSMenuItem!,float:NSMenuItem!,autoItem:NSMenuItem!
    var swap:NSMenuItem!,remove:NSMenuItem!,add:NSMenuItem!,more:NSMenuItem!,less:NSMenuItem!,undo:NSMenuItem!,replace:NSMenuItem!
    var space:NSRect { (panel.screen ?? NSScreen.main)?.visibleFrame.insetBy(dx:4,dy:3) ?? NSRect(x:0,y:0,width:1200,height:788) }

    func applicationDidFinishLaunching(_ note:Notification){
        let screens=NSScreen.screens
        let last=NSRectFromString(defaults.string(forKey:"layout2") ?? "")
        customWidth=defaults.object(forKey:"customWidth3")==nil ? last.width>0 : defaults.bool(forKey:"customWidth3")
        focus=min(capacity-1,max(0,defaults.integer(forKey:"focus3")))
        let display = screens.first(where:{$0.visibleFrame.contains(NSPoint(x:last.midX,y:last.midY)) && last.width>0}) ?? NSScreen.main
        let r=display?.visibleFrame.insetBy(dx:4,dy:3) ?? space
        if defaults.object(forKey:"paperSize2") != nil {size=limit(CGFloat(defaults.double(forKey:"paperSize2")),48,252)}
        let w=min(r.width,max(smallest,last.width>0 ? last.width:858))
        let h=min(r.height,ceil(size*1.98+49))
        let x=last.width>0 ? limit(last.minX,r.minX,r.maxX-w):r.midX-w/2
        let y=last.height>0 ? limit(last.maxY-h,r.minY,r.maxY-h):r.maxY-h
        panel.setFrame(NSRect(x:x.rounded(),y:y.rounded(),width:w,height:h),display:false)
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self,name:"line")
        config.userContentController.addScriptMessageHandler(self,contentWorld:.page,name:"photoMemory")
        let boot="window.sill=true;window.lineConfig={remember:true,size:\(Int(size)),maxHeight:\(Int(r.height))};"
        config.userContentController.addUserScript(WKUserScript(source:boot,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        web=PaperView(frame:panel.contentView!.bounds,configuration:config)
        web.navigationDelegate=self
        web.autoresizingMask=[.width,.height]
        web.setValue(false,forKey:"drawsBackground")
        web.underPageBackgroundColor = .clear
        web.allowsMagnification=false
        panel.owner=self;panel.contentView=web;panel.title="桌面晾衣绳"
        panel.level = .floating
        panel.collectionBehavior=[.canJoinAllSpaces,.ignoresCycle,.fullScreenAuxiliary]
        panel.isFloatingPanel=true;panel.hidesOnDeactivate=false;panel.becomesKeyOnlyIfNeeded=true
        panel.acceptsMouseMovedEvents=true;panel.backgroundColor = .clear
        panel.isOpaque=false;panel.hasShadow=false;panel.isReleasedWhenClosed=false
        setupMenu()
        guard let url=Bundle.main.url(forResource:"toy",withExtension:"html") else{NSApp.terminate(nil);return}
        web.loadFileURL(url,allowingReadAccessTo:url)
        showLine()
        NotificationCenter.default.addObserver(self,selector:#selector(adapt),name:NSApplication.didChangeScreenParametersNotification,object:nil)
    }
    func webView(_ w:WKWebView,decidePolicyFor a:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
        let url=Bundle.main.url(forResource:"toy",withExtension:"html")
        decisionHandler(a.request.url == url && (a.navigationType == .other || a.navigationType == .reload) ? .allow:.cancel)
    }
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
        guard message.frameInfo.isMainFrame,message.name=="line",let data=message.body as? [String:Any] else{return}
        if data["kind"] as? String=="memoryError" {
            writeIssue=true;updateMenu();return
        }
        if data["kind"] as? String=="pick",let slot=data["slot"] as? Int,(0..<count).contains(slot),
           let mode=data["mode"] as? String,["set","swap","append"].contains(mode) {
            choose(mode,start:slot);return
        }
        guard data["kind"] as? String=="geometry",let total=data["count"] as? Int,(1...capacity).contains(total),
              let height=data["height"] as? Int,(10...32000).contains(height),
              let current=data["actual"] as? Int,(1...252).contains(current),
              let visible=data["shown"] as? Int,(1...total).contains(visible),
              let start=data["first"] as? Int,(0...total-visible).contains(start),
              let anchor=data["focus"] as? Int,(0..<total).contains(anchor),
              let rawPins=data["pins"] as? [NSNumber],rawPins.count==1,
              let positions=data["centers"] as? [[NSNumber]],positions.count==visible,positions.allSatisfy({$0.count==2}) else{return}
        count=total;shown=visible;firstShown=start;actual=current;lastHeight=CGFloat(height)
        if focus != anchor {focus=anchor;defaults.set(focus,forKey:"focus3")}
        auto=data["auto"] as? Bool ?? false;hasPhotos=data["own"] as? Bool ?? false
        canUndo=data["canUndo"] as? Bool ?? false;busy=data["busy"] as? Bool ?? false
        centers=positions.map {NSPoint(x:$0[0].doubleValue,y:$0[1].doubleValue)}
        pins=rawPins.map{CGFloat($0.doubleValue)};rows=pins.count;web.pins=pins
        var width=panel.frame.width
        if data["fit"] as? Bool == true && !customWidth && panel.stretch==nil {
            width=max(width,ceil(CGFloat(total)*size*1.22+50))
        }
        resize(width,height:lastHeight)
        panel.invalidateCursorRects(for:web)
        updateMenu()
    }
    func hitPin(at p:NSPoint)->End? {
        guard pins.contains(where:{abs($0-p.y)<=20}) else{return nil}
        if abs(p.x-inset)<=19{return .left}
        if abs(p.x-panel.frame.width+inset)<=19{return .right}
        return nil
    }
    func cardIndex(_ p:NSPoint)->Int? {
        let w=CGFloat(actual)
        let local=centers.indices.reversed().first { i in
            abs(p.x-centers[i].x)<w*0.565 && p.y>centers[i].y-w*0.16 && p.y<centers[i].y+w*1.23
        }
        return local.map {firstShown+$0}
    }
    func onBareRope(_ p:NSPoint)->Bool {
        cardIndex(p)==nil && pins.contains(where:{p.y >= $0-17 && p.y <= $0+max(26,CGFloat(actual)*0.27)})
    }
    func selectCard(at p:NSPoint?){
        selected=p.flatMap{cardIndex($0)}
        updateMenu()
    }


    @discardableResult func command(_ title:String,_ action:Selector,key:String="")->NSMenuItem {
        let item=NSMenuItem(title:title,action:action,keyEquivalent:key)
        item.target=self;menu.addItem(item);return item
    }
    func slider(_ bar:NSSlider,_ label:String,_ output:NSTextField,_ low:Double,_ high:Double,_ action:Selector) {
        let item=NSMenuItem()
        let box=NSView(frame:NSRect(x:0,y:0,width:282,height:52))
        let title=NSTextField(labelWithString:label)
        title.font = .systemFont(ofSize:13,weight:.medium)
        title.frame=NSRect(x:18,y:27,width:91,height:19);box.addSubview(title)
        output.font = .monospacedDigitSystemFont(ofSize:12,weight:.regular)
        output.alignment = .right;output.textColor = .secondaryLabelColor
        output.frame=NSRect(x:104,y:27,width:158,height:19);box.addSubview(output)
        bar.frame=NSRect(x:17,y:3,width:246,height:24)
        bar.minValue=low;bar.maxValue=high;bar.isContinuous=true;bar.target=self;bar.action=action
        bar.setAccessibilityLabel(label)
        box.addSubview(bar);item.view=box;menu.addItem(item)
    }
    func setupMenu() {
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        if let symbol=NSImage(systemSymbolName:"photo.on.rectangle",accessibilityDescription:"桌面晾衣绳"){
            symbol.isTemplate=true;status.button?.image=symbol
        }else{status.button?.title="晾"}
        status.button?.toolTip="桌面晾衣绳　拖两端红钉可伸缩"
        menu.autoenablesItems=false;status.menu=menu
        lineTitle=NSMenuItem(title:"",action:nil,keyEquivalent:"");lineTitle.isEnabled=false;menu.addItem(lineTitle)
        onlyOne=command("只看 1 张",#selector(onePhoto))
        onlyTwo=command("只看 2 张",#selector(twoPhotos))
        earlier=command("上一张",#selector(previousPhoto))
        later=command("下一张",#selector(nextPhoto))
        slider(widthBar,"绳子长度",widthValue,Double(smallest-2*inset),Double(space.width-2*inset),#selector(stretchTo(_:)))
        slider(sizeBar,"相纸大小",sizeValue,48,252,#selector(zoomTo(_:)))
        command("拉到屏幕两边",#selector(fullLength))
        menu.addItem(.separator())
        swap=command("替换这一张…",#selector(replaceOne))
        setupMoveMenu()
        remove=command("取下这一张",#selector(removeOne))
        replace=command("换整组照片…",#selector(chooseSet))
        add=command("再加照片…",#selector(chooseMore))
        more=command("加一个夹子",#selector(moreCards))
        less=command("取下最后一张",#selector(lessCards))
        autoItem=command("示例张数跟随绳长",#selector(autoCards))
        undo=command("撤销上次照片调整",#selector(undoAction))
        setupMemoryMenu()
        menu.addItem(.separator())
        command("吹阵风",#selector(gust))
        resetItem=command("恢复示例画片",#selector(reset))
        float=command("悬浮在窗口上方",#selector(toggleLevel));float.state = .on
        command("移回屏幕上方",#selector(home))
        visibility=command("暂时收起",#selector(toggle))
        menu.addItem(.separator())
        let resizeHint=NSMenuItem(title:"收短会藏起照片，按住 ⇧ 拖可缩放",action:nil,keyEquivalent:"")
        resizeHint.isEnabled=false;menu.addItem(resizeHint)
        let hint=NSMenuItem(title:"按住 ⌥ 拖动整条绳，双击换图",action:nil,keyEquivalent:"")
        hint.isEnabled=false;menu.addItem(hint)
        command("退出桌面晾衣绳",#selector(quit),key:"q")
        updateMenu()
    }
    func updateMenu() {
        guard lineTitle != nil else{return}
        let enabled = !busy && !picking && !restoring && !quitting
        updateMemoryMenu(enabled)
        let range=shown==1 ? "\(firstShown+1)" : "\(firstShown+1)–\(firstShown+shown)"
        lineTitle.title=shown<count ? "第 \(range) 张　·　共 \(count) 张" : "桌面晾衣绳　·　\(count) 张"
        onlyOne.isEnabled=enabled
        onlyTwo.isEnabled=enabled && (count>=2 || auto)
        earlier.isHidden=shown==count;later.isHidden=shown==count
        earlier.isEnabled=enabled;later.isEnabled=enabled
        onlyOne.state=shown==1 ? .on:.off;onlyTwo.state=shown==2 ? .on:.off
        less.title=shown<count ? "取下画面中最后一张" : "取下最后一张"
        widthBar.maxValue=Double(max(smallest,space.width)-2*inset)
        widthBar.doubleValue=Double(panel.frame.width-2*inset)
        widthValue.stringValue="\(Int(panel.frame.width-2*inset)) 点"
        sizeBar.doubleValue=Double(size)
        sizeValue.stringValue=abs(actual-Int(size))>1 ? "\(Int(size)) 点 · 实际 \(actual)":"\(Int(size)) 点"
        more.isEnabled=count<capacity && enabled
        less.isEnabled=count>1 && enabled
        add.isEnabled=more.isEnabled;replace.isEnabled=enabled
        autoItem.isEnabled = !hasPhotos && enabled
        autoItem.state=auto ? .on:.off
        undo.isEnabled=canUndo && enabled
        swap.isHidden=selected==nil;remove.isHidden=selected==nil;less.isHidden=selected != nil
        swap.isEnabled=enabled;remove.isEnabled=less.isEnabled
        if let index=selected {
            swap.title="替换第 \(index+1) 张…"
            remove.title="取下第 \(index+1) 张"
        }
    }
    func configure(freeze:Bool=false,fit:Bool?=nil) {
        web.evaluateJavaScript("window.configureLine(\(Int(size)),\(Int(space.height)),\(freeze),\(fit ?? freeze))")
    }
    func apply(_ f:NSRect) {
        if f != panel.frame {panel.setFrame(f,display:true)}
        updateMenu()
    }
    func resize(_ width:CGFloat,height:CGFloat?=nil) {
        let r=space,old=panel.frame
        let w=min(r.width,max(width.rounded(),smallest)),h=min(r.height,height ?? old.height)
        let x=limit((old.minX+(old.width-w)*0.5).rounded(),r.minX,r.maxX-w)
        let y=limit(old.maxY-h,r.minY,r.maxY-h)
        apply(NSRect(x:x,y:y,width:w,height:h))
    }
    func remember(){
        // 窗口偏好与相册分开存，偏好里不写图片或文件路径。
        defaults.set(NSStringFromRect(panel.frame),forKey:"layout2")
        defaults.set(Double(size),forKey:"paperSize2")
        defaults.set(customWidth,forKey:"customWidth3")
        defaults.set(focus,forKey:"focus3")
    }
    func applicationWillTerminate(_ note:Notification){remember()}
    func showLine(){panel.orderFrontRegardless();visibility.title="暂时收起"}
    @objc func toggle(){
        if panel.isVisible {panel.orderOut(nil);visibility.title="再挂起来"}
        else{showLine()}
    }
    @objc func home(){
        let r=NSScreen.main?.visibleFrame.insetBy(dx:4,dy:3) ?? space
        let w=min(panel.frame.width,r.width),h=min(panel.frame.height,r.height)
        apply(NSRect(x:(r.midX-w/2).rounded(),y:r.maxY-h,width:w,height:h))
        configure();showLine();remember()
    }
    @objc func adapt(){resize(panel.frame.width,height:lastHeight);configure();remember()}
    @objc func stretchTo(_ sender:NSSlider){
        customWidth=true
        let width=CGFloat(sender.doubleValue.rounded())+2*inset
        resize(width)
        if !panel.isVisible {showLine()}
        remember()
    }
    @objc func zoomTo(_ sender:NSSlider){
        let keep=shown
        customWidth=true;size=CGFloat(sender.doubleValue.rounded())
        configure(freeze:true,fit:false)
        resize(ceil(50+CGFloat(keep)*size*1.22))
        if !panel.isVisible {showLine()}
        remember()
    }
    // 拖红钉与两个快捷操作都只改变可见范围，原相册由换图和编辑操作管理。
    func browse(_ index:Int){
        guard !auto && !restoring && !busy && !picking && !quitting && (0..<count).contains(index) else{return}
        web.evaluateJavaScript("window.sillBrowse(\(index))")
        showLine()
    }
    @objc func previousPhoto(){browse(firstShown>0 ? firstShown-1 : count-shown)}
    @objc func nextPhoto(){browse(firstShown+shown<count ? firstShown+1 : 0)}
    func compact(_ n:Int){
        guard !restoring && !busy && !picking && !quitting else{return}
        let first=min(selected ?? firstShown,max(0,count-n))
        customWidth=true
        if !auto {browse(first)}
        resize(ceil(50+CGFloat(n)*size*1.22))
        showLine();remember()
    }
    @objc func onePhoto(){compact(1)}
    @objc func twoPhotos(){compact(2)}
    @objc func fullLength(){customWidth=true;resize(space.width);showLine();remember()}
    @objc func toggleLevel(){
        float.state=float.state == .on ? .off:.on
        panel.level=float.state == .on ? .floating:.normal
        showLine()
    }
    @objc func gust(){showLine();web.evaluateJavaScript("window.gust()")}
    func action(_ name:String,index:Int = -1){
        guard !busy && !picking && !restoring && !quitting else{return}
        showLine();web.evaluateJavaScript("window.sillAction('\(name)',\(index))")
    }
    @objc func autoCards(){action("auto")}
    @objc func moreCards(){action("more")}
    @objc func lessCards(){action("less",index:firstShown+shown-1)}
    @objc func undoAction(){action("undo")}
    @objc func reset(){action("reset")}
    @objc func removeOne(){if let index=selected {action("less",index:index)}}
    @objc func replaceOne(){if let index=selected {choose("swap",start:index)}}
    @objc func chooseSet(){choose("set")}
    @objc func chooseMore(){choose("append")}


    func choose(_ mode:String,start:Int=0){
        guard !picking && !busy && !restoring && !quitting else{return}
        let allowed=mode=="swap" ? 1 : (mode=="append" ? capacity-count : capacity)
        guard allowed>0 else{return}
        picking=true;updateMenu()
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.image]
        let verb=mode=="swap" ? "替换第 \(start+1) 张" : (mode=="append" ? "再加照片" : "换整组照片")
        picker.message="\(verb) · 最多选 \(allowed) 张。缩略图和顺序会自动保存在这台 Mac 上。"
        picker.prompt="晾起来"
        picker.canChooseDirectories=false;picker.allowsMultipleSelection=allowed>1
        NSApp.activate(ignoringOtherApps:true)
        picker.level = .modalPanel
        picker.begin { [weak self] result in
            guard let self=self else{return}
            guard result == .OK else{self.picking=false;self.updateMenu();return}
            self.preparing=true
            let urls=picker.urls,files=Array(urls.prefix(allowed))
            DispatchQueue.global(qos:.userInitiated).async {
                let thumbs=files.compactMap{url in autoreleasepool{Toy.thumbnail(url)}}
                DispatchQueue.main.async {
                    guard !thumbs.isEmpty else {
                        self.finishImport(total:urls.count,allowed:allowed,added:0);return
                    }
                    self.showLine()
                    self.web.callAsyncJavaScript("return await window.placePictures(entries,slot,mode)",
                        arguments:["entries":thumbs,"slot":start,"mode":mode],in:nil,in:.page){ outcome in
                        let n:Int
                        switch outcome {
                        case .success(let number):n=(number as? NSNumber)?.intValue ?? 0
                        case .failure:n=0
                        }
                        self.finishImport(total:urls.count,allowed:allowed,added:n)
                    }
                }
            }
        }
    }
    func finishImport(total:Int,allowed:Int,added:Int) {
        picking=false;preparing=false;updateMenu()
        defer {if quitting {finishAfterSave()}}
        guard added<total else{return}
        let a=NSAlert();a.messageText=added==0 ? "图片没有挂上去":"已挂上 \(added) 张"
        var messages:[String]=[]
        if total>allowed {messages.append("这次最多能选 \(allowed) 张，已跳过超出的部分。")}
        if added<min(total,allowed){messages.append("有图片无法读取，可以试试 JPG 或 PNG。")}
        a.informativeText=messages.joined();a.runModal()
    }
    nonisolated static func thumbnail(_ url:URL)->String? {
        guard let src=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1200]
        guard let img=CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else{return nil}
        let alpha=[CGImageAlphaInfo.first,.last,.premultipliedFirst,.premultipliedLast].contains(img.alphaInfo)
        guard let data=NSBitmapImageRep(cgImage:img).representation(using:alpha ? .png:.jpeg,
             properties:[.compressionFactor:0.87]) else{return nil}
        return (alpha ? "data:image/png;base64,":"data:image/jpeg;base64,")+data.base64EncodedString()
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        if !flag {showLine()} else{gust()}
        return true
    }
}
// WKWebView 初次载入及内容进程重启都从同一个相册恢复，不先显示示例。
extension Toy: WKScriptMessageHandlerWithReply {
    func webView(_ w:WKWebView,didFinish navigation:WKNavigation!){
        restoring=true
        let epoch=UUID()
        loadID=epoch
        configure()
        memory.load { [weak self] album in
            guard let self=self,self.loadID==epoch else{return}
            self.restore(album.entries,incomplete:album.incomplete,epoch:epoch)
        }
    }
    func restore(_ entries:[[String:Any]],incomplete:Bool,epoch:UUID){
        web.callAsyncJavaScript("return await window.restoreAlbum(entries,first)",arguments:["entries":entries,"first":focus],
                                in:nil,in:.page){ [weak self] result in
            guard let self=self,self.loadID==epoch else{return}
            var failures=0
            switch result {
            case .success(let value):failures=(value as? NSNumber)?.intValue ?? -1
            case .failure:failures = -1
            }
            if failures<0 && !entries.isEmpty {
                self.restore([],incomplete:true,epoch:epoch)
                return
            }
            self.readIssue=incomplete || failures != 0
            self.restoring=false
            self.busy=false
            self.updateMenu()
        }
    }
    func webViewWebContentProcessDidTerminate(_ w:WKWebView){
        loadID=UUID();restoring=true;busy=false;writing=false
        updateMenu()
        w.reload()
    }
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage,
                               replyHandler:@escaping(Any?,String?)->Void) {
        guard message.frameInfo.isMainFrame,message.name=="photoMemory",
              let data=message.body as? [String:Any],
              let automatic=data["automatic"] as? Bool,let entries=data["entries"] as? [[String:Any]] else{
            replyHandler(false,nil);return
        }
        let epoch=loadID
        writing=true;updateMenu()
        memory.save(entries:entries,automatic:automatic){ [weak self] ok in
            if let self=self,self.loadID==epoch {
                self.writing=false;self.writeIssue = !ok
                if ok {self.readIssue=false;self.remember()}
                self.updateMenu()
            }
            replyHandler(ok,nil)
        }
    }
    @objc func retrySave(){
        guard writeIssue && !restoring && !writing else{return}
        web.callAsyncJavaScript("return await window.retryAlbum()",arguments:[:],in:nil,in:.page){_ in}
    }
    func setupMemoryMenu(){
        memoryItem=command("照片和顺序会自动保存到本机",#selector(retrySave))
    }
    func updateMemoryMenu(_ enabled:Bool){
        if restoring {memoryItem.title="正在挂回上次的照片…"}
        else if writing {memoryItem.title="正在保存照片和顺序…"}
        else if writeIssue {memoryItem.title="照片未保存，点此重试"}
        else if readIssue {memoryItem.title="有记录无法读取，已保留原记录"}
        else if hasPhotos {memoryItem.title="已在本机记住照片和顺序"}
        else {memoryItem.title="照片和顺序会自动保存到本机"}
        memoryItem.isEnabled=enabled && writeIssue && !writing
        resetItem.title=(hasPhotos || readIssue || writeIssue) ? "恢复示例并清除照片记录" : "恢复示例画片"
        resetItem.isEnabled=enabled
        moveItem.isHidden=selected==nil
        moveItem.isEnabled=enabled && count>1
        if let i=selected {
            moveItem.title="调整第 \(i+1) 张的位置"
            for it in moveItem.submenu?.items ?? [] {
                it.isEnabled=it.tag<0 ? i>0 : i<count-1
            }
        }
    }
    func setupMoveMenu(){
        moveItem=NSMenuItem(title:"调整位置",action:nil,keyEquivalent:"")
        let sub=NSMenu();sub.autoenablesItems=false
        for (name,delta) in [("移到最前面",-2),("往前移一张",-1),("往后移一张",1),("移到最后面",2)] {
            let item=NSMenuItem(title:name,action:#selector(movePhoto(_:)),keyEquivalent:"")
            item.tag=delta;item.target=self;sub.addItem(item)
        }
        moveItem.submenu=sub;menu.addItem(moveItem)
    }
    @objc func movePhoto(_ sender:NSMenuItem){
        let steps=[-2:"first",-1:"previous",1:"next",2:"last"]
        if let i=selected,let name=steps[sender.tag]{action(name,index:i)}
    }

    // 菜单退出先在正常事件循环里等写入，结束后再把退出请求交给 AppKit。
    @objc func quit(){
        guard !quitting else{return}
        if restoring && !preparing && !writing {NSApp.terminate(nil);return}
        quitting=true;updateMenu()
        if !preparing {finishAfterSave()}
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if exitApproved || (restoring && !writing && !preparing) {return .terminateNow}
        systemQuit=true
        if !quitting {quit()}
        return .terminateLater
    }
    func finishAfterSave(){
        let ticket=UUID();exitTicket=ticket
        let timeout=Timer(timeInterval:15,repeats:false){[weak self] _ in
            MainActor.assumeIsolated { self?.finishExit(ticket,ok:false) }
        }
        RunLoop.main.add(timeout,forMode:.common)
        RunLoop.main.add(timeout,forMode:.modalPanel)
        web.callAsyncJavaScript("return await window.waitForAlbum()",arguments:[:],in:nil,in:.page){ [weak self] outcome in
            guard let self=self else{return}
            let ok:Bool
            switch outcome {
            case .success(let value):ok=(value as? Bool) ?? false
            case .failure:ok=false
            }
            self.memory.afterPendingSaves {
                timeout.invalidate()
                self.finishExit(ticket,ok:ok)
            }
        }
    }
    func finishExit(_ ticket:UUID,ok:Bool){
        guard quitting && ticket==exitTicket else{return}
        exitTicket=nil
        var leave=ok && !writeIssue
        if !leave {
            let a=NSAlert()
            a.messageText="最新的照片排列还没保存"
            a.informativeText="退出后可能只能恢复上次成功保存的排列。可以取消退出，在相纸菜单中点「照片未保存，点此重试」。"
            a.addButton(withTitle:"取消退出")
            a.addButton(withTitle:"仍然退出")
            leave=a.runModal() == .alertSecondButtonReturn
        }
        exitApproved=leave
        if !leave {quitting=false;writeIssue=true;updateMenu()}
        if systemQuit {
            systemQuit=false
            NSApp.reply(toApplicationShouldTerminate:leave)
        }else if leave {NSApp.terminate(nil)}
    }
}

let application=NSApplication.shared
let toy=Toy()
application.setActivationPolicy(.accessory)
application.delegate=toy
application.run()
