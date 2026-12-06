import UIKit

/// Writing comments and replies from the comments panel. A sent comment shows up at once at the top
/// (a reply under its thread), the way the YouTube app does it, without waiting for a reload.
extension WatchViewController {
    private static let commentPoster = InnertubeClient()

    func setupCommentComposer() {
        let box = commentsPanel.enableComposer()
        box.onSend = { [weak self] text, target, done in
            self?.sendComment(text, replyTo: target, done: done)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(commentReplyRequested(_:)), name: .commentReplyRequested, object: nil
        )
    }

    @objc func commentReplyRequested(_ note: Notification) {
        guard let comment = note.userInfo?["comment"] as? Comment else { return }
        let isReply = note.userInfo?["isReply"] as? Bool ?? false
        if !isCommentsExpanded { expandComments() }
        commentsPanel.composer?.refreshAvatar()
        commentsPanel.composer?.beginReply(to: comment, mention: isReply)
    }

    private func sendComment(_ text: String, replyTo target: Comment?, done: @escaping (Bool) -> Void) {
        guard OAuthClient.shared.isSignedIn else {
            showCommentNotice("Чтобы писать комментарии, войди в аккаунт Google на вкладке «Вы»")
            done(false)
            return
        }
        let videoId = initialVideo.id
        // YouTube replies are one level deep: an answer to a reply goes to its thread.
        let thread = target.flatMap { t in
            commentThreads.firstIndex { $0.comment.id == t.id || $0.replies.contains { $0.id == t.id } }
        }
        let parentId = thread.map { commentThreads[$0].comment.id } ?? target?.id
        Self.commentPoster.postComment(videoId: videoId, text: text, replyTo: parentId) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    self.insertLocalComment(text, thread: target == nil ? nil : thread)
                    done(true)
                case .failure:
                    self.showCommentNotice("YouTube не принял комментарий, попробуй ещё раз")
                    done(false)
                }
            }
        }
    }

    private func insertLocalComment(_ text: String, thread: Int?) {
        let vault = AccountVault.shared
        let me = vault.accounts.first { $0.id == vault.activeID }
        let comment = Comment(
            id: "local-\(UUID().uuidString)",
            authorName: me?.name ?? "Вы",
            authorChannelId: nil,
            authorAvatarURL: me?.avatarURL,
            content: text,
            publishedTime: "только что",
            likeCount: nil,
            replyCount: nil,
            isPinned: false,
            replyContinuation: nil
        )
        if let thread, commentThreads.indices.contains(thread) {
            commentThreads[thread].replies.append(comment)
            commentThreads[thread].isExpanded = true
        } else {
            commentThreads.insert(CommentThread(comment: comment), at: 0)
        }
        renderComments()
        if thread == nil {
            commentsTableView.setContentOffset(CGPoint(x: 0, y: -commentsTableView.adjustedContentInset.top), animated: true)
        }
    }

    private func showCommentNotice(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .cancel))
        present(alert, animated: true)
    }
}
