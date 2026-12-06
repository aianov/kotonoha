import Foundation

/// Posting a comment or a reply from the signed in account. The params the endpoints want are small
/// protobufs naming the video (and the comment replied to); they are built here instead of being read
/// from a signed in watch page, which the anonymous comments request never sees.
extension InnertubeClient {
    enum CommentPostError: Error {
        case notSignedIn
        case rejected(String)
    }

    func postComment(
        videoId: String,
        text: String,
        replyTo commentId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard OAuthClient.shared.isSignedIn else {
            completion(.failure(CommentPostError.notSignedIn))
            return
        }
        OAuthClient.shared.validToken { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let token):
                self.sendComment(videoId: videoId, text: text, replyTo: commentId, token: token, useWeb: false, completion: completion)
            }
        }
    }

    private func sendComment(
        videoId: String,
        text: String,
        replyTo commentId: String?,
        token: String,
        useWeb: Bool,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        var body = useWeb ? webContext : tvContext
        body["commentText"] = text
        let path: String
        if let commentId {
            path = "comment/create_comment_reply"
            body["createReplyParams"] = Self.replyParams(videoId: videoId, commentId: commentId)
        } else {
            path = "comment/create_comment"
            body["createCommentParams"] = Self.commentParams(videoId: videoId)
        }
        let headers: [String: String] = useWeb
            ? [
                HTTPHeader.contentType: HTTPHeaderValue.contentTypeJSON,
                HTTPHeader.authorization: "Bearer \(token)",
                HTTPHeader.xYoutubeClientName: "1",
                HTTPHeader.xYoutubeClientVersion: "2.20260206.01.00",
                HTTPHeader.userAgent: UserAgent.chromeDesktop,
                HTTPHeader.origin: AppURLs.YouTube.base,
                HTTPHeader.referer: AppURLs.YouTube.base + "/"
            ]
            : [
                HTTPHeader.contentType: HTTPHeaderValue.contentTypeJSON,
                HTTPHeader.authorization: "Bearer \(token)",
                HTTPHeader.xYoutubeClientName: "7",
                HTTPHeader.xYoutubeClientVersion: "7.20260311.12.00"
            ]
        execute(
            urlString: "\(baseURL)/\(path)",
            body: body,
            headers: headers,
            sendsCookies: false,
            logTag: useWeb ? "comment(web)" : "comment(tv)"
        ) { json -> String? in
            let status = (json["actionResult"] as? [String: Any])?["status"] as? String
            if status == "STATUS_SUCCEEDED" || json["actions"] != nil { return "ok" }
            return nil
        } completion: { [weak self] result in
            switch result {
            case .success:
                VoiceLog.write("comment posted via \(useWeb ? "web" : "tv")")
                completion(.success(()))
            case .failure(let error):
                VoiceLog.write("comment failed via \(useWeb ? "web" : "tv"): \(error)")
                if !useWeb, let self {
                    self.sendComment(videoId: videoId, text: text, replyTo: commentId, token: token, useWeb: true, completion: completion)
                } else {
                    completion(.failure(error))
                }
            }
        }
    }

    /// CreateCommentParams { video_id = 2; params { index = 1 } = 5; number = 10 }.
    static func commentParams(videoId: String) -> String {
        var p = ParamWriter()
        p.string(2, videoId)
        var inner = ParamWriter()
        inner.varint(1, 0)
        p.message(5, inner)
        p.varint(10, 7)
        return p.data.base64EncodedString()
    }

    /// CreateCommentReplyParams { video_id = 2; comment_id = 4; params { unknown = 1 } = 5; unknown = 10 }.
    static func replyParams(videoId: String, commentId: String) -> String {
        var p = ParamWriter()
        p.string(2, videoId)
        p.string(4, commentId)
        var inner = ParamWriter()
        inner.varint(1, 0)
        p.message(5, inner)
        p.varint(10, 7)
        return p.data.base64EncodedString()
    }
}

/// Just enough protobuf writing for request params: varints, strings and nested messages.
struct ParamWriter {
    private(set) var data = Data()

    private mutating func raw(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            data.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        data.append(UInt8(v))
    }

    mutating func varint(_ field: Int, _ value: UInt64) {
        raw(UInt64(field << 3))
        raw(value)
    }

    mutating func string(_ field: Int, _ value: String) {
        bytes(field, Data(value.utf8))
    }

    mutating func message(_ field: Int, _ value: ParamWriter) {
        bytes(field, value.data)
    }

    private mutating func bytes(_ field: Int, _ value: Data) {
        raw(UInt64(field << 3 | 2))
        raw(UInt64(value.count))
        data.append(value)
    }
}
