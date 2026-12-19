// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

/// The client opens a server menu; it cannot vote, order a taxi, or spend money itself.
final class NativeBarvikhaQuickDeckPanel: UIViewController, UITableViewDelegate, UITableViewDataSource {
    var onOpen: ((BarvikhaDeckEntry) -> Void)?
    private var deck = BarvikhaQuickDeck()
    private var transition = BarvikhaPauseTransition()
    private let segment = UISegmentedControl(items: ["Закреплённые", "Все действия"])
    private let table = UITableView(frame: .zero, style: .plain)
    private let note = UILabel()
    private var visible: [BarvikhaDeckEntry] { segment.selectedSegmentIndex == 0 ? deck.pins : BarvikhaDeckEntry.allCases }
    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(red: 0.06, green: 0.08, blue: 0.11, alpha: 0.98)
        let title = BarvikhaArt.label("Пульт игрока", size: 22, bold: true)
        title.accessibilityTraits.insert(.header)
        let close = UIButton(type: .system)
        close.setTitle("В игру", for: .normal)
        close.accessibilityIdentifier = "barvikha.deck.close"
        close.accessibilityLabel = "Закрыть пульт и вернуться в игру"
        close.addAction(UIAction { [weak self] _ in self?.leave() }, for: .touchUpInside)
        segment.selectedSegmentIndex = 0
        segment.accessibilityIdentifier = "barvikha.deck.filter"
        segment.addAction(UIAction { [weak self] _ in self?.refresh(resetScroll: true) }, for: .valueChanged)
        note.font = .preferredFont(forTextStyle: .footnote); note.numberOfLines = 2; note.textColor = .secondaryLabel
        table.backgroundColor = .clear; table.rowHeight = UITableView.automaticDimension; table.estimatedRowHeight = 56
        table.dataSource = self; table.delegate = self; table.accessibilityIdentifier = "barvikha.deck.list"
        let header = UIStackView(arrangedSubviews: [title, UIView(), close])
        header.axis = .horizontal; header.alignment = .center
        let stack = UIStackView(arrangedSubviews: [header, segment, note, table])
        stack.axis = .vertical; stack.spacing = 5; stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -4),
            close.widthAnchor.constraint(greaterThanOrEqualToConstant: 64),
            close.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        refresh()
    }

    private func refresh(resetScroll: Bool = false) {
        note.text = deck.pins.isEmpty && segment.selectedSegmentIndex == 0
            ? "Пока пусто. В разделе «Все действия» нажми звезду рядом с нужным экраном."
            : "Закреплено: \(deck.pins.count) из \(BarvikhaQuickDeck.limit). Строка открывает экран, звезда меняет пульт."
        table.reloadData()
        if resetScroll { table.setContentOffset(.zero, animated: false) }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { visible.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let entry = visible[indexPath.row], card = entry.card
        // At most nine rows. Build each accessory with one binding to its stable enum ID.
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var item = cell.defaultContentConfiguration()
        item.text = card.title; item.secondaryText = card.command
        item.image = UIImage(systemName: card.symbol); item.imageProperties.tintColor = BarvikhaArt.gold
        cell.contentConfiguration = item; cell.backgroundColor = .clear
        cell.accessibilityIdentifier = "barvikha.deck.open." + entry.rawValue
        let pin = UIButton(type: .system), pinned = deck.pins.contains(entry)
        pin.frame = CGRect(x: 0, y: 0, width: 48, height: 48)
        pin.tintColor = BarvikhaArt.gold; pin.setImage(UIImage(systemName: pinned ? "star.fill" : "star"), for: .normal)
        pin.accessibilityLabel = (pinned ? "Открепить: " : "Закрепить: ") + card.title
        pin.accessibilityIdentifier = "barvikha.deck.pin." + entry.rawValue
        pin.addAction(UIAction { [weak self] _ in self?.toggle(entry) }, for: .touchUpInside)
        cell.accessoryView = pin
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard visible.indices.contains(indexPath.row), let open = onOpen else { return }
        let entry = visible[indexPath.row]
        leave { open(entry) }
    }
    private func toggle(_ entry: BarvikhaDeckEntry) {
        guard !transition.finishing else { return }
        let result = deck.toggle(entry)
        if result == .full {
            note.text = "Все четыре места заняты. Сначала открепи одно действие."
            UIAccessibility.post(notification: .announcement, argument: note.text)
            return
        }
        refresh()
        UIAccessibility.post(notification: .announcement, argument: result == .added ? "Закреплено" : "Откреплено")
    }
    private func leave(_ callback: (() -> Void)? = nil) {
        guard transition.begin() else { return }
        view.isUserInteractionEnabled = false
        dismiss(animated: false, completion: callback)
    }
}
