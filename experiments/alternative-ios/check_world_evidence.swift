import Foundation

@main struct CheckWorldEvidence {
    static func main() {
        var report:[String:Any]=[
            "preparedBarvikha":true, "characterActive":true, "activeCell":"c59",
            "feet":[Float(10.125),-20.25,30.5], "cameraHeading":Float(1.25),
            "nickname":"must-not-leak","endpoint":"also-private"
        ]
        func render()->String? {BarvikhaWorldEvidence.make(report:report,version:"0.24.0",build:"35",cache:"cache-test_1")}
        guard let encoded=render() else{fatalError("ready cell rejected")}
        precondition(encoded.contains("c59") && encoded.contains("0.24.0 (35)") && encoded.contains("cache-test_1"))
        precondition(encoded.contains("10.1 / -20.2 / 30.5") || encoded.contains("10.1 / -20.3 / 30.5"))
        precondition(!encoded.contains("must-not-leak") && !encoded.contains("also-private"))
        report["characterActive"]=false;precondition(render()==nil)
        report["characterActive"]=true
        report["preparedBarvikha"]=false;precondition(render()==nil)
        report["preparedBarvikha"]=true
        report["activeCell"]="c59\nprivate";precondition(render()==nil)
        report["activeCell"]="c59"
        report["feet"]=[Float.nan,0,0];precondition(render()==nil)
        report["feet"]=[Float(0),1];precondition(render()==nil)
        report["feet"]=[Float(100_000),0,0];precondition(render()==nil)
        report["feet"]=[Float(1),2,3]
        report["cameraHeading"]=Float.infinity;precondition(render()?.contains("камеры: ?")==true)
        print("World evidence: 10 checks passed")
    }
}
