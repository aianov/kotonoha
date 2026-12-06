import UIKit

/// The comment box pinned under the comments list, as in the YouTube app: the account avatar and a
/// rounded field; replying shows who the answer goes to above it. It rides on top of the keyboard.
final class CommentComposerView: UIView, UITextViewDelegate {
    /// Text, the comment answered (nil for a new comment) and a callback with the outcome.
    var onSend: ((String, Comment?, @escaping (Bool) -> Void) -> Void)?

    private let separator = UIView()
    private let avatar = ThumbnailImageView(frame: .zero)
    private let field = UITextView()
    private let placeholder = UILabel()
    private let sendButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let replyBar = UIView()
    private let replyLabel = UILabel()
    private let replyClose = UIButton(type: .system)
    private let column = UIStackView()
    private var fieldHeight: NSLayoutConstraint?
    private(set) var replyTarget: Comment?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not implemented")
    }

    func applyTheme(_ theme: ThemeManager) {
        backgroundColor = theme.background
        separator.backgroundColor = theme.separator
        field.backgroundColor = theme.isDark ? UIColor(white: 0.15, alpha: 1) : UIColor(white: 0.93, alpha: 1)
        field.textColor = theme.primaryText
        field.keyboardAppearance = theme.isDark ? .dark : .default
        placeholder.textColor = theme.secondaryText
        replyLabel.textColor = theme.secondaryText
        replyClose.tintColor = theme.secondaryText
        refreshAvatar()
    }

    func refreshAvatar() {
        let vault = AccountVault.shared
        let me = vault.accounts.first { $0.id == vault.activeID }
        avatar.setAvatar(url: me?.avatarURL.flatMap(URL.init(string:)), name: me?.name ?? "")
    }

    /// Opens the keyboard for an answer to a comment, with @author already typed like YouTube does.
    func beginReply(to comment: Comment, mention: Bool) {
        replyTarget = comment
        replyLabel.text = "Ответ для \(comment.authorName)"
        replyBar.isHidden = false
        if mention, field.text.isEmpty {
            let handle = comment.authorName.hasPrefix("@") ? comment.authorName : "@" + comment.authorName
            field.text = handle + " "
        }
        textViewDidChange(field)
        field.becomeFirstResponder()
    }

    func beginComment() {
        field.becomeFirstResponder()
    }

    @objc private func cancelReply() {
        replyTarget = nil
        replyBar.isHidden = true
        // Only the @mention typed for the reply goes away with it.
        let typed = field.text.trimmingCharacters(in: .whitespaces)
        if typed.hasPrefix("@"), !typed.contains(" ") { field.text = "" }
        textViewDidChange(field)
    }

    @objc private func send() {
        let text = field.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let onSend else { return }
        sendButton.isHidden = true
        spinner.startAnimating()
        field.isEditable = false
        onSend(text, replyTarget) { [weak self] ok in
            guard let self else { return }
            self.spinner.stopAnimating()
            self.sendButton.isHidden = false
            self.field.isEditable = true
            guard ok else { return }
            self.field.text = ""
            self.replyTarget = nil
            self.replyBar.isHidden = true
            self.textViewDidChange(self.field)
            self.field.resignFirstResponder()
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
        let has = !textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendButton.isEnabled = has
        sendButton.alpha = has ? 1 : 0.35
        let fits = textView.sizeThatFits(CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)).height
        fieldHeight?.constant = min(max(36, fits), 120)
        textView.isScrollEnabled = fits > 120
    }

    private func setup() {
        translatesAutoresizingMaskIntoConstraints = false
        avatar.layer.cornerRadius = 14
        avatar.layer.masksToBounds = true
        field.font = UIFont.systemFont(ofSize: 15)
        field.layer.cornerRadius = 18
        field.layer.cornerCurve = .continuous
        field.textContainerInset = UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        field.isScrollEnabled = false
        field.delegate = self
        placeholder.text = "Добавьте комментарий"
        placeholder.font = UIFont.systemFont(ofSize: 15)
        sendButton.setImage(UIImage(systemName: "arrow.up.circle.fill",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)), for: .normal)
        sendButton.tintColor = UIColor(red: 1, green: 0.13, blue: 0.13, alpha: 1)
        sendButton.addTarget(self, action: #selector(send), for: .touchUpInside)
        sendButton.isEnabled = false
        sendButton.alpha = 0.35
        spinner.hidesWhenStopped = true
        replyLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        replyClose.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)), for: .normal)
        replyClose.addTarget(self, action: #selector(cancelReply), for: .touchUpInside)
        replyBar.isHidden = true

        let row = UIView()
        for v in [avatar, field, placeholder, sendButton, spinner] {
            v.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(v)
        }
        for v in [replyLabel, replyClose] {
            v.translatesAutoresizingMaskIntoConstraints = false
            replyBar.addSubview(v)
        }
        column.axis = .vertical
        column.spacing = 6
        column.addArrangedSubview(replyBar)
        column.addArrangedSubview(row)
        for v in [separator, column] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        let height = field.heightAnchor.constraint(equalToConstant: 36)
        fieldHeight = height
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),

            column.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            replyLabel.leadingAnchor.constraint(equalTo: replyBar.leadingAnchor, constant: 40),
            replyLabel.topAnchor.constraint(equalTo: replyBar.topAnchor),
            replyLabel.bottomAnchor.constraint(equalTo: replyBar.bottomAnchor),
            replyClose.leadingAnchor.constraint(equalTo: replyLabel.trailingAnchor, constant: 6),
            replyClose.centerYAnchor.constraint(equalTo: replyLabel.centerYAnchor),
            replyClose.widthAnchor.constraint(equalToConstant: 28),
            replyClose.heightAnchor.constraint(equalToConstant: 24),

            avatar.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            avatar.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -4),
            avatar.widthAnchor.constraint(equalToConstant: 28),
            avatar.heightAnchor.constraint(equalToConstant: 28),

            field.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 10),
            field.topAnchor.constraint(equalTo: row.topAnchor),
            field.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            height,

            placeholder.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: 15),
            placeholder.centerYAnchor.constraint(equalTo: field.centerYAnchor),

            sendButton.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: 6),
            sendButton.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            sendButton.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 36),
            sendButton.heightAnchor.constraint(equalToConstant: 36),
            spinner.centerXAnchor.constraint(equalTo: sendButton.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: sendButton.centerYAnchor)
        ])
    }
}
