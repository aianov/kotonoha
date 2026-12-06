import UIKit

final class ClosureButton: UIButton {
    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(fire), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func fire() { onTap?() }
}

// MARK: - Minimize chevron on the video, like YouTube

extension VideoPlayerView {
    private static let minimizeTag = 0x6D696E

    func installMinimizeButton(_ action: @escaping () -> Void) {
        if let existing = controlsView.viewWithTag(Self.minimizeTag) as? ClosureButton {
            existing.onTap = action
            return
        }
        let button = ClosureButton(type: .custom)
        button.tag = Self.minimizeTag
        button.onTap = action
        button.setImage(UIImage(systemName: "chevron.down",
                                withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)), for: .normal)
        button.tintColor = .white
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.4
        button.layer.shadowRadius = 3
        button.layer.shadowOffset = .zero
        button.translatesAutoresizingMaskIntoConstraints = false
        controlsView.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.leadingAnchor, constant: 4),
            button.topAnchor.constraint(equalTo: controlsView.safeAreaLayoutGuide.topAnchor, constant: 2),
            button.widthAnchor.constraint(equalToConstant: 48),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
    }
}
