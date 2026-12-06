import UIKit

/// A full width bottom bar like the YouTube app: hairline on top, icon over a small label, the selected
/// tab with a filled icon. It sits over the system tab bar, which stays in place (invisible) so safe areas
/// and the mini player keep their geometry.
final class YouTubeTabBar: UIView {
    var onSelect: ((Int) -> Void)?
    private let stack = UIStackView()
    private let hairline = UIView()
    private var buttons: [UIButton] = []
    private var symbols: [(String, String)] = []
    private var dark = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        hairline.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hairline)
        NSLayoutConstraint.activate([
            hairline.topAnchor.constraint(equalTo: topAnchor),
            hairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.heightAnchor.constraint(equalToConstant: 52),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setItems(_ items: [(title: String, tag: Int, image: UIImage?)]) {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        symbols = []
        for (index, item) in items.enumerated() {
            let pair: (String, String)
            switch item.tag {
            case DefaultTab.home.tabTag: pair = ("house", "house.fill")
            case DefaultTab.subscriptions.tabTag: pair = ("play.square.stack", "play.square.stack.fill")
            case DefaultTab.library.tabTag: pair = ("person.crop.circle", "person.crop.circle.fill")
            default: pair = ("", "")
            }
            symbols.append(pair)
            var config = UIButton.Configuration.plain()
            config.imagePlacement = .top
            config.imagePadding = 3
            config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 2, trailing: 0)
            config.attributedTitle = AttributedString(item.title, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 10, weight: .regular)]))
            config.image = pair.0.isEmpty ? item.image?.withRenderingMode(.alwaysTemplate) : UIImage(systemName: pair.0)
            config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 21, weight: .regular)
            let button = UIButton(configuration: config)
            button.tag = index
            button.addAction(UIAction { [weak self] _ in
                Feedback.select()
                self?.onSelect?(index)
            }, for: .touchUpInside)
            buttons.append(button)
            stack.addArrangedSubview(button)
        }
    }

    func setSelected(_ index: Int) {
        for (i, button) in buttons.enumerated() {
            let selected = i == index
            var config = button.configuration
            if i < symbols.count, !symbols[i].0.isEmpty {
                config?.image = UIImage(systemName: selected ? symbols[i].1 : symbols[i].0)
            }
            config?.baseForegroundColor = dark ? .white : .label
            if var title = config?.attributedTitle {
                title.font = UIFont.systemFont(ofSize: 10, weight: selected ? .semibold : .regular)
                config?.attributedTitle = title
            }
            button.configuration = config
            button.alpha = selected ? 1 : 0.85
        }
    }

    func applyTheme(forceDark: Bool = false) {
        let theme = ThemeManager.shared
        dark = forceDark || theme.isDark
        backgroundColor = forceDark ? .black : theme.background
        hairline.backgroundColor = dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 0, alpha: 0.12)
        tintColor = dark ? .white : .label
    }
}
