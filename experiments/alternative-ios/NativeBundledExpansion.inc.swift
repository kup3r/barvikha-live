// SPDX-License-Identifier: AGPL-3.0-only
struct BarvikhaBundledExpansion:Decodable {
    let schema:Int,filename:String,bytes:Int64,sha256:String,baseContentID:String,contentID:String
    let skinCount:Int,vehicleCount:Int
    static var bundled:Self? {
        guard let url=Bundle.main.url(forResource:"model-expansion",withExtension:"json"),
              let data=try? Data(contentsOf:url),let spec=try? JSONDecoder().decode(Self.self,from:data),
              spec.schema==1,spec.filename=="Barvikha-model-expansion.zip",
              (1...500_000_000).contains(spec.bytes),NativeResourceManifest.validDigest(spec.sha256),
              NativeResourceManifest.validDigest(spec.baseContentID),NativeResourceManifest.validDigest(spec.contentID)
        else{return nil};return spec
    }
    var url:URL? {Bundle.main.url(forResource:"Barvikha-model-expansion",withExtension:"zip")}
}
extension NativeResourceStore {
    @discardableResult
    func installBundled(_ spec:BarvikhaBundledExpansion,progress:@escaping(Progress)->Void,
                        completion:@escaping(Result<Snapshot,Error>)->Void)->Operation {
        perform(progress:progress,completion:completion){operation,update in
            guard let location=spec.url else{throw Failure.missing(spec.filename)}
            let (size,digest)=try self.digest(location,expectedBytes:spec.bytes,operation:operation)
            guard size==spec.bytes,digest==spec.sha256 else{throw Failure.checksum("Дополнительные модели")}
            let archive=try Archive(url:location,accessMode:.read)
            guard let entry=archive[NativeResourceManifest.filename],entry.type == .file,entry.uncompressedSize<4*1024*1024 else{throw Failure.invalid("Нет каталога моделей")}
            var data=Data()
            let crc=try archive.extract(entry,bufferSize:128*1024){block in
                try operation.check();guard data.count+block.count<=4*1024*1024 else{throw Failure.invalid("Каталог моделей слишком большой")};data.append(block)
            }
            guard crc==entry.checksum else{throw Failure.checksum("Каталог моделей")}
            let manifest=try NativeResourceManifest.decode(data)
            guard manifest.contentID==spec.contentID else{throw Failure.checksum("Версия моделей")}
            let allowed=Set(manifest.resources.map{"blobs/"+$0.sha256}).union([NativeResourceManifest.filename])
            var seen=Set<String>()
            for item in archive {
                guard item.type == .file,allowed.contains(item.path),seen.insert(item.path).inserted else{throw Failure.invalid("Посторонняя запись в пакете моделей")}
            }
            // Unchanged base blobs are verified by install() before acquire is
            // called. Missing/corrupt base data cannot be invented by this delta.
            try self.install(manifest,origin:nil,operation:operation,update:update){item in
                guard let entry=archive["blobs/"+item.sha256],entry.type == .file,entry.uncompressedSize==UInt64(item.bytes) else{throw Failure.missing(item.path)}
                let destination=self.root.appendingPathComponent("staging/\(UUID().uuidString).partial")
                guard self.files.createFile(atPath:destination.path,contents:nil) else{throw Failure.invalid("Недостаточно места для моделей")}
                do {
                    let handle=try FileHandle(forWritingTo:destination);defer{try? handle.close()};var count:Int64=0
                    let crc=try archive.extract(entry,bufferSize:128*1024){block in
                        try operation.check();count+=Int64(block.count);guard count<=item.bytes else{throw Failure.invalid("Размер модели превышен")};try handle.write(contentsOf:block)
                    }
                    guard count==item.bytes,crc==entry.checksum else{throw Failure.checksum(item.path)}
                    return .download(destination)
                }catch{try? self.files.removeItem(at:destination);throw error}
            }
        }
    }
}
