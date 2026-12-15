// SPDX-License-Identifier: AGPL-3.0-only
struct BarvikhaPublishedCache:Decodable {
    let url:URL
    let bytes:Int64
    let sha256:String
    let contentID:String
}

extension NativeResourceStore {
    @discardableResult
    func installPublished(_ spec:BarvikhaPublishedCache,progress:@escaping(Progress)->Void,
                          completion:@escaping(Result<Snapshot,Error>)->Void)->Operation {
        perform(progress:progress,completion:completion) {operation,update in
            guard spec.url.scheme=="https",spec.url.host=="github.com",
                  spec.url.path.hasPrefix("/kup3r/barvikha-live/releases/download/native-cache-"),
                  (1...1_600_000_000).contains(spec.bytes),NativeResourceManifest.validDigest(spec.sha256),
                  NativeResourceManifest.validDigest(spec.contentID) else {throw Failure.invalid("Некорректный источник кэша")}
            let location=self.root.appendingPathComponent("staging/\(UUID().uuidString).zip")
            defer {try? self.files.removeItem(at:location)}
            let transfer=BarvikhaCacheDownload(spec:spec,operation:operation,destination:location) {received in
                update(Progress(phase:"Загрузка кэша",completedFiles:0,totalFiles:1,
                    completedBytes:received,totalBytes:spec.bytes,currentPath:nil))
            }
            try transfer.run()
            let (size,digest)=try self.digest(location,expectedBytes:spec.bytes,operation:operation)
            guard size==spec.bytes,digest==spec.sha256 else {throw Failure.checksum("Архив кэша")}
            let archive=try Archive(url:location,accessMode:.read)
            guard let entry=archive[NativeResourceManifest.filename],entry.type == .file,
                  entry.uncompressedSize<4*1024*1024 else {throw Failure.invalid("Нет каталога кэша")}
            var bytes=Data()
            let crc=try archive.extract(entry,bufferSize:128*1024) {block in
                try operation.check();guard bytes.count+block.count<=4*1024*1024 else {throw Failure.invalid("Каталог слишком большой")}
                bytes.append(block)
            }
            guard crc==entry.checksum else {throw Failure.checksum("Каталог кэша")}
            let manifest=try NativeResourceManifest.decode(bytes)
            guard manifest.contentID==spec.contentID else {throw Failure.checksum("Версия кэша")}
            let expected=Set(manifest.resources.map{"blobs/"+$0.sha256}).union([NativeResourceManifest.filename])
            var seen=Set<String>()
            for item in archive {
                guard item.type == .file,expected.contains(item.path),seen.insert(item.path).inserted else {
                    throw Failure.invalid("Посторонняя запись в архиве кэша")
                }
            }
            guard seen==expected else {throw Failure.invalid("Архив кэша неполон")}
            try self.install(manifest,origin:nil,operation:operation,update:update) {item in
                guard let entry=archive["blobs/"+item.sha256],entry.uncompressedSize==UInt64(item.bytes) else {throw Failure.missing(item.path)}
                let file=self.root.appendingPathComponent("staging/\(UUID().uuidString).partial")
                guard self.files.createFile(atPath:file.path,contents:nil) else {throw Failure.invalid("Недостаточно места для кэша")}
                do {
                    let handle=try FileHandle(forWritingTo:file);defer {try? handle.close()}
                    var count:Int64=0
                    let crc=try archive.extract(entry,bufferSize:128*1024) {block in
                        try operation.check();count+=Int64(block.count)
                        guard count<=item.bytes else {throw Failure.invalid("Размер ресурса превышен")}
                        try handle.write(contentsOf:block)
                    }
                    guard count==item.bytes,crc==entry.checksum else {throw Failure.checksum(item.path)}
                    return .download(file)
                } catch {try? self.files.removeItem(at:file);throw error}
            }
        }
    }
}

private final class BarvikhaCacheDownload:NSObject,URLSessionDownloadDelegate {
    private let spec:BarvikhaPublishedCache,operation:NativeResourceStore.Operation,destination:URL
    private let progress:(Int64)->Void
    private let done=DispatchSemaphore(value:0)
    private var failure:Error?
    private var receivedFile=false
    init(spec:BarvikhaPublishedCache,operation:NativeResourceStore.Operation,destination:URL,progress:@escaping(Int64)->Void) {
        self.spec=spec;self.operation=operation;self.destination=destination;self.progress=progress
    }
    func run() throws {
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=90;config.timeoutIntervalForResource=7200
        let session=URLSession(configuration:config,delegate:self,delegateQueue:nil)
        defer {session.invalidateAndCancel();operation.attach(nil)}
        let task=session.downloadTask(with:spec.url);operation.attach(task);task.resume();done.wait()
        try operation.check();if let failure {throw failure}
        guard receivedFile else {throw NativeResourceStore.Failure.invalid("Кэш не загружен")}
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) {
        let allowed=Set(["github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"])
        completionHandler(request.url?.scheme=="https" && allowed.contains(request.url?.host ?? "") ? request:nil)
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didWriteData bytesWritten:Int64,
                    totalBytesWritten:Int64,totalBytesExpectedToWrite:Int64) {
        if totalBytesWritten>spec.bytes {failure=NativeResourceStore.Failure.invalid("Размер загрузки превышен");downloadTask.cancel()}
        progress(min(spec.bytes,totalBytesWritten))
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didFinishDownloadingTo location:URL) {
        do {
            try operation.check()
            guard let response=downloadTask.response as? HTTPURLResponse,response.statusCode==200,
                  let size=(try FileManager.default.attributesOfItem(atPath:location.path)[.size] as? NSNumber)?.int64Value,
                  size==spec.bytes else {throw NativeResourceStore.Failure.invalid("Сервер вернул неполный кэш")}
            try FileManager.default.moveItem(at:location,to:destination);receivedFile=true
        } catch {failure=error}
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
        if failure==nil {failure=error};done.signal()
    }
}
