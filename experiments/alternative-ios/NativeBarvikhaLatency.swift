// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Network
import Darwin

/// Read-only SA-MP query echo. Unknown/disabled queries remain unavailable;
/// this is not reported as a RakNet transport-statistic measurement.
final class BarvikhaServerLatency {
    private let queue=DispatchQueue(label:"barvikha.server.latency")
    private var connection:NWConnection?
    private var next:Double=0
    private var generation=UUID()
    private var lastReply:UUID?
    private(set) var milliseconds:Int?
    deinit {connection?.cancel()}
    func poll(endpoint:String,now:Double) {
        guard now>=next else{return};next=now+5
        guard let colon=endpoint.lastIndex(of:":"),let port=UInt16(endpoint[endpoint.index(after:colon)...]),port>0 else{return}
        let host=String(endpoint[..<colon]);var address=in_addr()
        guard inet_pton(AF_INET,host,&address)==1 else {milliseconds=nil;return}
        var request=Data("SAMP".utf8)
        withUnsafeBytes(of:&address.s_addr){request.append(contentsOf:$0)}
        request.append(UInt8(port&255));request.append(UInt8(port>>8));request.append(112)
        var nonce=UInt32.random(in:UInt32.min...UInt32.max)
        withUnsafeBytes(of:&nonce){request.append(contentsOf:$0)}
        let packet=request,token=UUID();generation=token;lastReply=nil;connection?.cancel()
        let connection=NWConnection(host:NWEndpoint.Host(host),port:NWEndpoint.Port(rawValue:port)!,using:.udp)
        self.connection=connection
        connection.stateUpdateHandler={[weak self,weak connection] state in
            guard let self,let connection else{return}
            if case .ready=state {
                let start=ProcessInfo.processInfo.systemUptime
                connection.send(content:packet,completion:.contentProcessed{[weak self,weak connection] error in
                    guard let self,let connection,error==nil else{return}
                    connection.receiveMessage{[weak self,weak connection] data,_,_,error in
                        let elapsed=ProcessInfo.processInfo.systemUptime-start
                        DispatchQueue.main.async{[weak self] in
                            guard let self,self.generation==token else{return}
                            self.milliseconds=error==nil && data==packet && elapsed>=0 && elapsed<3 ? max(1,Int((elapsed*1000).rounded())):nil
                            self.lastReply=self.milliseconds == nil ? nil:token
                        }
                        connection?.cancel()
                    }
                })
            }
        }
        connection.start(queue:queue)
        queue.asyncAfter(deadline:.now()+3){[weak self,weak connection] in
            connection?.cancel()
            DispatchQueue.main.async{[weak self] in
                guard let self,self.generation==token else{return}
                // A successful reply has already set a value on the main queue.
                if self.lastReply != token {self.milliseconds=nil}
            }
        }
    }
}
