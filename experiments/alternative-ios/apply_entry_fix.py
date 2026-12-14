"""Apply the documented AGPL menu adaptation to the pinned research source.

This changes normal entry routing only. It does not mark missing game files
as installed, alter a verifier or fabricate a successful server connection.
"""
from pathlib import Path
import hashlib
import json
import shutil
import sys

source = Path(sys.argv[1]).resolve()
here = Path(__file__).resolve().parent
target = source / "ios/App/HomeViewController.swift"
original = target.read_bytes().replace(b"\r\n", b"\n")
assert hashlib.sha256(original).hexdigest() == "4e808b35e5674284c44215eb83a144c194fe1c7f95a16e6a7f425fa98c6977d6"
text = original.decode("utf-8")

def replace(old, new):
    global text
    assert text.count(old) == 1, f"Unexpected upstream entry anchor: {old[:90]}"
    text = text.replace(old, new)

legacy = '''        let legacy=UIButton(type:.system);legacy.setTitle("JOIN SA-MP / OPEN.MP",for:.normal);legacy.titleLabel?.font=bodyFont(size:17)
        legacy.addTarget(self,action:#selector(connectLegacyWorld),for:.touchUpInside)
        registerMenuControl(legacy);content.addArrangedSubview(legacy)
'''
replace(legacy, "")
replace('        content.addArrangedSubview(label("CONNECT TO YOUR SERVER. DISCORD SIGN IN IS OPTIONAL.",size:16,color:.white))',
'''        content.addArrangedSubview(label("CRMP / SA-MP — ИГРОВОЙ СЕРВЕР",size:20,color:.white))
        let legacy=UIButton(type:.system)
        legacy.setTitle("ВОЙТИ В CRMP / SA-MP",for:.normal)
        legacy.titleLabel?.font=menuFont(size:24)
        legacy.backgroundColor = .white
        legacy.setTitleColor(.black,for:.normal)
        legacy.heightAnchor.constraint(greaterThanOrEqualToConstant:48).isActive=true
        legacy.accessibilityIdentifier="barvikha.sampEntry"
        legacy.addTarget(self,action:#selector(connectLegacyWorld),for:.touchUpInside)
        registerMenuControl(legacy);content.addArrangedSubview(legacy)
        content.addArrangedSubview(label("Сначала установите совместимые игровые файлы. Кэш старой Барвихи ещё требует адаптации. Адрес игрового сервера вводится на следующем экране.",size:15,color:.white))
        let files=UIButton(type:.system)
        files.setTitle("УСТАНОВИТЬ / ПРОВЕРИТЬ ИГРОВЫЕ ФАЙЛЫ",for:.normal)
        files.titleLabel?.font=bodyFont(size:17)
        files.accessibilityIdentifier="barvikha.gameFiles"
        files.addTarget(self,action:#selector(openLocalGameFiles),for:.touchUpInside)
        registerMenuControl(files);content.addArrangedSubview(files)
        content.addArrangedSubview(label("СЛУЖБА РАЗРАБОТКИ ZGTA · HTTP. Поля ниже не предназначены для IP CRMP / SA-MP.",size:15,color:.lightGray))''')
replace('play.setTitle("PLAY ON THIS SERVER",for:.normal)', 'play.setTitle("ОТКРЫТЬ ВЕБ-СЛУЖБУ ZGTA",for:.normal)')
replace('status.text="ENTER THE ADDRESS SHOWN BY ZGTA:SA SHARE ON YOUR MAC."',
        'status.text="Для CRMP / SA-MP используйте верхнюю кнопку. Сервер файлов нужен только для режима разработки."')
replace('    @objc private func connectLegacyWorld() { presentLegacyWorld(usingISO: useISOForPrimary) }',
'''    @objc private func openLocalGameFiles() {
        guard active, !checking, presentedViewController == nil else { return }
        view.endEditing(true)
        let files = NativeGameFilesViewController(coordinator: .shared)
        files.modalPresentationStyle = .fullScreen
        present(files, animated: !menuMotionReduced)
    }

    @objc private func connectLegacyWorld() {
        let store = NativeResourceStore.shared
        let resources = store.snapshot
        let route = NativeLegacyEntryRoute.resolve(
            hasOriginalReceipt: FileManager.default.fileExists(
                atPath: store.root.appendingPathComponent(NativeISORegionInstallation.receiptName).path),
            hasPreparedInstallation: resources.mode == .installed && resources.hasPlayableInstallation)
        switch route {
        case .originalInstallation:
            presentLegacyWorld(usingISO: true)
        case .preparedInstallation:
            presentLegacyWorld(usingISO: false)
        case .gameFilesRequired:
            status.text = "Совместимые игровые файлы пока не установлены. Открыта установка файлов; IP игрового сервера здесь не нужен."
            openLocalGameFiles()
        }
    }''')
target.write_bytes(text.encode("utf-8"))
policy = source / "ios/App/NativeLegacyEntryRoute.swift"
shutil.copyfile(here / policy.name, policy)
changed = {p.relative_to(source).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
           for p in [target, policy]}
report = {
    "variant": "local-files-entry",
    "upstreamCommit": "033fd7e8a4ea8bf475858100cb67d63718fa9406",
    "changedFiles": changed,
    "scope": "Explicit normal SA-MP entry, local resource gate and separate development HTTP labels",
    "cacheAdapted": False,
    "serverJoinVerified": False
}
(source / "barvikha-entry-patch.json").write_text(json.dumps(report, indent=2)+"\n", encoding="utf-8")
print(json.dumps(report, indent=2))
