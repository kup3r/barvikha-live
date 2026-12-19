"""Exercise the real composed deck routing and session guard with a UI/transport recorder."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

def method(text, name):
    start = text.index("private func " + name + "(")
    brace = text.index("{", start)
    pos, depth = brace + 1, 1
    while depth:
        depth += (text[pos] == "{") - (text[pos] == "}")
        pos += 1
    return text[start:pos].removeprefix("private ")

def main(engine):
    app = engine / "ios/App"
    controller = (app / "NativeGameViewController.swift").read_text()
    controls = (app / "BarvikhaLauncher/NativeBarvikhaInterface.swift").read_text()
    assert "missions.addGestureRecognizer(deckHold)" in controller
    assert "if gesture.state == .began { _ = accessBarvikhaDeck() }" in controller
    assert 'missions.addTarget(self,action:#selector(openBarvikhaStats),for:.touchUpInside)' in controller
    assert 'self?.leavePanel(onQuickDeck)' in controls
    assert 'self.isCurrentBarvikhaMapSession(samp,pausedGeneration)' in controller
    main = """
enum State { case spawned, selecting }
enum Style { case overFullScreen }
class NativeSAMPClient { var gameplayGeneration: UInt64 = 1; var state: State = .spawned; var spectating = false }
class NativeSAMPWorldConnection { let client = NativeSAMPClient() }
class Network {
    var legacy: AnyObject? = NativeSAMPWorldConnection()
    var lines = [String]()
    func sendChat(_ line: String) { lines.append(line) }
}
class NativeBarvikhaQuickDeckPanel {
    var onOpen: ((BarvikhaDeckEntry) -> Void)?
    var modalPresentationStyle: Style = .overFullScreen
}
class Host {
    let network = Network()
    var gameStopped = false, sessionPlayable = true, canNavigateMenus = true, legacySelection = false
    var legacyDialog: Int? = nil
    var shown: NativeBarvikhaQuickDeckPanel?
    var resets = 0
    func resetControls(){ resets += 1 }
    func present(_ view: NativeBarvikhaQuickDeckPanel, animated: Bool){ shown = view }
""" + method(controller, "isCurrentBarvikhaMapSession") + "\n" + method(controller, "accessBarvikhaDeck") + """
}
func exercise(_ change: (Host, NativeSAMPClient) -> Void) {
    let host = Host(), client = NativeSAMPWorldConnection()
    host.network.legacy = client
    precondition(host.accessBarvikhaDeck() && host.resets == 1 && host.network.lines.isEmpty)
    let callback = host.shown!.onOpen!; host.shown = nil
    change(host,client.client); callback(.taxi)
    precondition(host.network.lines.isEmpty)
}
let live = Host()
precondition(live.accessBarvikhaDeck() && live.network.lines.isEmpty)
live.shown?.onOpen?(.landmarks)
precondition(live.network.lines == ["/landmarks"])
exercise { host, _ in host.network.legacy = NativeSAMPWorldConnection() }
exercise { _, client in client.gameplayGeneration += 1 }
exercise { _, client in client.state = .selecting }
exercise { _, client in client.spectating = true }
exercise { host, _ in host.canNavigateMenus = false }
exercise { host, _ in host.gameStopped = true }
exercise { host, _ in host.legacyDialog = 1 }
exercise { host, _ in host.legacySelection = true }
exercise { host, _ in host.sessionPlayable = false }
func denied(_ alter: (Host) -> Void) {
    let host = Host(); alter(host)
    precondition(!host.accessBarvikhaDeck() && host.shown == nil && host.resets == 0 && host.network.lines.isEmpty)
}
denied { $0.network.legacy = nil }
denied { $0.legacySelection = true }
denied { $0.canNavigateMenus = false }
denied { $0.legacyDialog = 2 }
denied { $0.sessionPlayable = false }
print("Quick deck routing: 1 valid route, 9 stale/blocked callbacks, 5 blocked opens")
"""
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        source, binary = folder / "main.swift", folder / "probe"
        source.write_text(main)
        subprocess.run([os.environ.get("SWIFTC","swiftc"), "-module-cache-path", str(folder/"modules"),
                        str(app/"BarvikhaLauncher/NativeBarvikhaQuickDeck.swift"), str(source), "-o", str(binary)],check=True)
        subprocess.run([str(binary)],check=True)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine",type=Path)
    main(parser.parse_args().engine)
