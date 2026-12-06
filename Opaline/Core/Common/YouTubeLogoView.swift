import UIKit

/// The red play badge and wordmark at the top left, like the YouTube app.
final class YouTubeLogoView: UIView {
    /// Region of the study language next to the wordmark: JP, KR.
    private let region = UILabel()

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 112, height: 28))
        let badge = UIImageView(image: UIImage(systemName: "play.rectangle.fill",
                                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .bold)))
        badge.tintColor = UIColor(red: 1, green: 0, blue: 0.05, alpha: 1)
        let label = UILabel()
        label.text = "YouTube"
        label.font = UIFont.systemFont(ofSize: 20, weight: .heavy)
        label.textColor = ThemeManager.shared.primaryText
        label.attributedText = NSAttributedString(string: "YouTube", attributes: [
            .kern: -0.8, .font: UIFont.systemFont(ofSize: 20, weight: .heavy), .foregroundColor: ThemeManager.shared.primaryText,
        ])
        updateRegion()
        NotificationCenter.default.addObserver(self, selector: #selector(updateRegion), name: UserDefaults.didChangeNotification, object: nil)
        let stack = UIStackView(arrangedSubviews: [badge, label, region])
        stack.spacing = 3
        stack.alignment = .center
        stack.setCustomSpacing(1, after: label)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func updateRegion() {
        // Defaults can change on any thread.
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.updateRegion() }
            return
        }
        let text = StudyLanguages.selected.region
        guard region.attributedText?.string != text else { return }
        region.attributedText = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 9, weight: .semibold), .foregroundColor: UIColor.secondaryLabel,
        ])
    }

    override var intrinsicContentSize: CGSize { CGSize(width: 112, height: 28) }
}
