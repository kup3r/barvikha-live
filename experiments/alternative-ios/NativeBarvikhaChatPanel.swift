import UIKit

/// Uses the device keyboard; only server-confirmed messages enter history.
final class NativeChatPanel: UIViewController, UITextFieldDelegate {
    var onSend: ((String) -> Void)?
    private let history = UITextView(), input = UITextField(), card = UIView()
    private let channelButton = UIButton(type: .system), hint = UILabel()
    private var lines: [String] = []
    private var channel = BarvikhaChatChannel(rawValue: UserDefaults.standard.string(forKey: "barvikha.chatChannel") ?? "") ?? .ordinary

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        card.backgroundColor = UIColor(red: 0.12, green: 0.17, blue: 0.20, alpha: 0.98)
        card.layer.cornerRadius = 14
        card.layer.borderColor = UIColor.systemYellow.withAlphaComponent(0.4).cgColor
        card.layer.borderWidth = 1
        view.addSubview(history); view.addSubview(card)
        history.backgroundColor = .clear; history.textColor = .white
        history.font = .systemFont(ofSize: 12, weight: .medium)
        history.isEditable = false; history.isSelectable = true
        history.accessibilityIdentifier = "barvikha.chat.history"
        channelButton.tintColor = .systemYellow
        channelButton.contentHorizontalAlignment = .leading
        channelButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        channelButton.showsMenuAsPrimaryAction = true
        channelButton.accessibilityIdentifier = "barvikha.chat.channel"
        let close = UIButton(type: .system)
        let name = UIButton(type: .system), players = UIButton(type: .system)
        name.setImage(UIImage(systemName:"person.crop.circle"),for:.normal);name.tintColor = .systemYellow
        name.accessibilityLabel="Имя персонажа";name.addTarget(self,action:#selector(openName),for:.touchUpInside)
        players.setImage(UIImage(systemName:"person.3"),for:.normal);players.tintColor = .systemYellow
        players.accessibilityLabel="Список игроков TAB";players.addTarget(self,action:#selector(openPlayers),for:.touchUpInside)
        close.setImage(UIImage(systemName: "xmark"), for: .normal); close.tintColor = .white
        close.accessibilityLabel = "Закрыть чат"
        close.addTarget(self, action: #selector(closeChat), for: .touchUpInside)
        input.attributedPlaceholder = NSAttributedString(string: "Сообщение или /команда", attributes: [.foregroundColor: UIColor.lightGray])
        input.textColor = .white; input.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        input.font = .systemFont(ofSize: 16); input.layer.cornerRadius = 8
        input.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1)); input.leftViewMode = .always
        input.autocorrectionType = .no; input.autocapitalizationType = .none
        input.smartQuotesType = .no; input.smartDashesType = .no
        input.returnKeyType = .send; input.enablesReturnKeyAutomatically = true; input.delegate = self
        input.accessibilityLabel = "Сообщение в чат"; input.accessibilityIdentifier = "barvikha.chat.input"
        input.addTarget(self, action: #selector(updateHint), for: .editingChanged)
        let send = UIButton(type: .system)
        send.setImage(UIImage(systemName: "arrow.up.circle.fill"), for: .normal); send.tintColor = .systemYellow
        send.accessibilityLabel = "Отправить сообщение"
        send.addTarget(self, action: #selector(sendChat), for: .touchUpInside)
        hint.font = .systemFont(ofSize: 11); hint.textColor = .lightGray; hint.numberOfLines = 2
        for item in [channelButton, name, players, close, input, send, hint] {card.addSubview(item); item.translatesAutoresizingMaskIntoConstraints = false}
        card.translatesAutoresizingMaskIntoConstraints = false; history.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            card.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -4),
            card.heightAnchor.constraint(equalToConstant: 116),
            channelButton.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            channelButton.topAnchor.constraint(equalTo: card.topAnchor, constant: 2),
            channelButton.heightAnchor.constraint(equalToConstant: 32),
            channelButton.trailingAnchor.constraint(equalTo: name.leadingAnchor, constant: -8),
            name.trailingAnchor.constraint(equalTo: players.leadingAnchor, constant: -6),
            players.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -6),
            name.centerYAnchor.constraint(equalTo:close.centerYAnchor),players.centerYAnchor.constraint(equalTo:close.centerYAnchor),
            name.widthAnchor.constraint(equalToConstant:36),name.heightAnchor.constraint(equalToConstant:32),
            players.widthAnchor.constraint(equalToConstant:36),players.heightAnchor.constraint(equalToConstant:32),
            close.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
            close.topAnchor.constraint(equalTo: card.topAnchor), close.widthAnchor.constraint(equalToConstant: 40), close.heightAnchor.constraint(equalToConstant: 36),
            input.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            input.topAnchor.constraint(equalTo: channelButton.bottomAnchor, constant: 2), input.heightAnchor.constraint(equalToConstant: 40),
            input.trailingAnchor.constraint(equalTo: send.leadingAnchor, constant: -8),
            send.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            send.centerYAnchor.constraint(equalTo: input.centerYAnchor), send.widthAnchor.constraint(equalToConstant: 40), send.heightAnchor.constraint(equalToConstant: 40),
            hint.leadingAnchor.constraint(equalTo: input.leadingAnchor), hint.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            hint.topAnchor.constraint(equalTo: input.bottomAnchor, constant: 3), hint.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -3),
            history.leadingAnchor.constraint(equalTo: card.leadingAnchor), history.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            history.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            history.bottomAnchor.constraint(equalTo: card.topAnchor, constant: -2)
        ])
        updateMenu(); update(lines)
    }
    override func viewDidAppear(_ animated: Bool) {super.viewDidAppear(animated); input.becomeFirstResponder()}
    func update(_ next: [String]) {
        lines = next; guard isViewLoaded else {return}
        history.text = next.suffix(40).joined(separator: "\n")
        if !history.text.isEmpty {history.scrollRangeToVisible(NSRange(location: history.text.utf16.count - 1, length: 1))}
    }
    private func updateMenu() {
        channelButton.setTitle("\(channel.title)  ▾", for: .normal)
        channelButton.menu = UIMenu(title: "Канал чата", children: BarvikhaChatChannel.allCases.map {item in
            UIAction(title: item.title, state: item == channel ? .on : .off) {[weak self] _ in
                self?.channel = item; UserDefaults.standard.set(item.rawValue, forKey: "barvikha.chatChannel"); self?.updateMenu()
            }
        }); updateHint()
    }
    @objc private func updateHint() {
        hint.textColor = .lightGray
        let text = input.text ?? ""
        if !text.isEmpty {
            do {_ = try BarvikhaChatRouting.wireText(text, channel: channel)}
            catch let error as BarvikhaChatRouting.Failure {hint.text = error.rawValue; hint.textColor = .systemOrange; return}
            catch {return}
        }
        hint.text = text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/") ? "Команда серверу" : "\(channel.hint) · \(text.count)/100"
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {sendChat(); return false}
    @objc private func sendChat() {
        do {let text = try BarvikhaChatRouting.wireText(input.text ?? "", channel: channel); onSend?(text); closeChat()}
        catch let error as BarvikhaChatRouting.Failure {hint.text = error.rawValue; hint.textColor = .systemOrange}
        catch {hint.text = "Не удалось подготовить сообщение"}
    }
    @objc private func closeChat() {input.resignFirstResponder(); dismiss(animated: true)}
    @objc private func openName() {onSend?("/nick");closeChat()}
    @objc private func openPlayers() {onSend?("/tab");closeChat()}
}
