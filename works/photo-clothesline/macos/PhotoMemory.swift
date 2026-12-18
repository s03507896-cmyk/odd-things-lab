import Foundation
import ImageIO

// 一份有顺序的相册。只存已裁好的画面和示例编号，原始照片始终由用户保管。
// 在单独的串行队列处理磁盘和图片数据，避免调整顺序时反复跨 WebKit 传输图片。
final class PhotoMemory {
    private struct Slot: Codable {
        let style:Int
        let image:Data?
    }
    private struct Album: Codable {
        let version:Int
        let slots:[Slot]
    }
    enum MemoryError: Error { case invalid }
    struct Loaded {
        let entries:[[String:Any]]
        let incomplete:Bool
    }
    private let folder:URL
    private let file:URL
    private var previous:[Slot]=[]
    private let queue=DispatchQueue(label:"studio.toys.photoline.album",qos:.userInitiated)
    private let fm=FileManager.default
    private let maxSlots=48
    private let limitBytes=2_000_000

    init(directory:URL?=nil) {
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let identifier=Bundle.main.bundleIdentifier ?? "studio.toys.local.photoline"
        folder=directory ?? support.appendingPathComponent(identifier,isDirectory:true)
        file=folder.appendingPathComponent("Photos-v1.plist")
    }
    private func isThumbnail(_ data:Data)->Bool {
        guard data.count<=limitBytes,data.starts(with:[0xff,0xd8]),data.suffix(2)==Data([0xff,0xd9]),
              let src=CGImageSourceCreateWithData(data as CFData,nil),
              let props=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w=props[kCGImagePropertyPixelWidth] as? Int,let h=props[kCGImagePropertyPixelHeight] as? Int
        else {return false}
        return w==h && (1...900).contains(w)
    }

    // 缺失或损坏的单张留在原位，不把排在它后面的照片往前挪。
    private func read() throws -> Loaded {
        previous=[]
        guard fm.fileExists(atPath:file.path) else{return Loaded(entries:[],incomplete:false)}
        let size=try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max
        guard size<=maxSlots*limitBytes+131072 else{throw MemoryError.invalid}
        let bytes=try Data(contentsOf:file,options:.mappedIfSafe)
        let album=try PropertyListDecoder().decode(Album.self,from:bytes)
        guard album.version==1,(1...maxSlots).contains(album.slots.count) else{throw MemoryError.invalid}
        var entries:[[String:Any]]=[],incomplete=false
        for (i,slot) in album.slots.enumerated(){
            let style=(0..<maxSlots).contains(slot.style) ? slot.style : i
            var item:[String:Any]=["style":style]
            var image=slot.image
            if let bytes=image {
                if isThumbnail(bytes){item["jpeg"]=bytes.base64EncodedString()}
                else {image=nil;incomplete=true}
            }
            if style != slot.style {incomplete=true}
            previous.append(Slot(style:style,image:image));entries.append(item)
        }
        return Loaded(entries:entries,incomplete:incomplete)
    }
    func load(completion:@escaping(Loaded)->Void){
        queue.async { [self] in
            let result=autoreleasepool { (try? read()) ?? Loaded(entries:[],incomplete:true) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func commit(_ entries:[[String:Any]],automatic:Bool) throws {
        if automatic {
            guard entries.isEmpty else{throw MemoryError.invalid}
            if fm.fileExists(atPath:file.path){try fm.removeItem(at:file)}
            previous=[]
            return
        }
        guard (1...maxSlots).contains(entries.count) else{throw MemoryError.invalid}
        let next:[Slot]=try entries.map { row in
            if let old=row["from"] as? Int {
                guard previous.indices.contains(old) else{throw MemoryError.invalid}
                return previous[old]
            }
            guard let style=row["style"] as? Int,(0..<maxSlots).contains(style) else{throw MemoryError.invalid}
            if row["jpeg"] != nil {
                guard let text=row["jpeg"] as? String,text.utf8.count<=limitBytes*4/3+4,
                      let data=Data(base64Encoded:text),isThumbnail(data) else{throw MemoryError.invalid}
                return Slot(style:style,image:data)
            }
            return Slot(style:style,image:nil)
        }
        let encoder=PropertyListEncoder();encoder.outputFormat = .binary
        let bytes=try encoder.encode(Album(version:1,slots:next))
        try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        // 完整写好再替换，写入失败让上次可用的相册继续留在原处。
        let tmp=folder.appendingPathComponent(".new-"+UUID().uuidString)
        defer{try? fm.removeItem(at:tmp)}
        try bytes.write(to:tmp,options:.withoutOverwriting)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:tmp.path)
        guard rename(tmp.path,file.path)==0 else{throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))}
        previous=next
    }
    func save(entries:[[String:Any]],automatic:Bool,completion:@escaping(Bool)->Void){
        queue.async { [self] in
            let ok=autoreleasepool { ()->Bool in
                do {try commit(entries,automatic:automatic);return true} catch{return false}
            }
            DispatchQueue.main.async {completion(ok)}
        }
    }
    func afterPendingSaves(_ completion:@escaping()->Void){
        queue.async {DispatchQueue.main.async {completion()}}
    }
}
