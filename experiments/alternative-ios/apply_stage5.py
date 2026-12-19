"""Map-close intent only: all administrative authority remains in barviha.pwn."""
from pathlib import Path
import shutil

def patch(app:Path):
    here=Path(__file__).resolve().parent
    shutil.copy2(here/'NativeBarvikhaMapIntent.swift',app/'BarvikhaLauncher/NativeBarvikhaMapIntent.swift')
    def edit(name,before,after):
        p=app/name;s=p.read_text(encoding='utf-8');assert s.count(before)==1,(name,before[:80]);p.write_text(s.replace(before,after),encoding='utf-8')
    edit('NativeGameViewController.swift','        map.modalPresentationStyle = .overFullScreen','''        map.onClosed={[weak self,weak mapClient] selection in
            guard let self,self.isCurrentBarvikhaMapSession(mapClient,mapGeneration)else{return}
            switch selection {
            case .gps(let id):
                guard self.barvikhaClientState.places.contains(where:{$0.id==id})else{return}
                self.network.sendChat("/bvmapclosed \\(id)")
            case .personal(let point):
                self.renderer?.barvikhaMapDestination(point){[weak self,weak mapClient] position in
                    guard let self,self.isCurrentBarvikhaMapSession(mapClient,mapGeneration)else{return}
                    guard let position,let command=BarvikhaMapIntent.command(point:position) else{self.status.text="Для этой метки не найдена поверхность. Выберите другую точку.";return}
                    self.network.sendChat(command)
                }
            }
        }
        map.modalPresentationStyle = .overFullScreen''')
    # Read a verified installed SCL2 cell without moving the player, streaming the
    # renderer or querying a remote PC. Decoding stays off the main/render thread.
    edit('NativeWorldRenderer.swift','    private func collisionFor(_ point: SIMD3<Float>) -> WorldCollision? {','''    func barvikhaMapDestination(_ point:SIMD2<Float>,completion:@escaping(SIMD3<Float>?)->Void) {
        guard preparedBarvikhaGameplay,!isInterior,let cell=BarvikhaMapIntent.cell(point),let server else{completion(nil);return}
        let url=server.path("game/world/c\\(cell).col.bin")
        DispatchQueue.global(qos:.userInitiated).async {
            let position:SIMD3<Float>?
            if let data=try? NativeResourceStore.shared.localResource(for:url,maximumBytes:32*1024*1024)?.0,
               let collision=try? WorldCollision(data:data),
               let z=collision.height(x:point.x,y:point.y,near:1400,maxDrop:1450),z >= -50,z<=1399 {
                position=SIMD3(point.x,point.y,z+1.05)
            }else{position=nil}
            DispatchQueue.main.async{completion(position)}
        }
    }
    private func collisionFor(_ point: SIMD3<Float>) -> WorldCollision? {''')
