import SwiftUI
import UIKit

/// Redrawing these ran once per cell instance, so a screen filling up cost
/// ~20 offscreen draws. Callers are all cell/button setup on the main
/// thread, so a plain dictionary needs no lock.
private var resizedNavBarIconCache: [String: UIImage] = [:]

/// Nav-bar icons are PNG assets drawn at their point size and tinted by the
/// bar; shared with `NotificationsBellButton`.
func resizedNavBarIcon(_ name: String, size: CGFloat) -> UIImage? {
    let key = "\(name)@\(size)"
    if let cached = resizedNavBarIconCache[key] {
        return cached
    }
    guard let img = UIImage(named: name) else {
        return nil
    }
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
    let resized = renderer.image { _ in
        img.draw(in: CGRect(origin: .zero, size: CGSize(width: size, height: size)))
    }
    .withRenderingMode(.alwaysTemplate)
    resizedNavBarIconCache[key] = resized
    return resized
}

/// Builds and manages the shared navigation bar buttons (Search + Settings + Profile/Avatar).
/// Call `install(in:)` from any UIViewController that needs them.
final class ToolbarManager {
    static let shared = ToolbarManager()

    var searchViewControllerFactory: (() -> SearchViewController)?

    private init() {}

    // MARK: - Install buttons in a view controller

    func install(in vc: UIViewController) {
        let searchBtn = UIBarButtonItem(
            image: resizedNavBarIcon("icon_Magnifyingglass", size: 22),
            style: .plain,
            target: vc,
            action: #selector(UIViewController.toolbarOpenSearch)
        )

        let settingsBtn = UIBarButtonItem(
            image: resizedNavBarIcon("icon_Gear", size: 22),
            style: .plain,
            target: vc,
            action: #selector(UIViewController.toolbarOpenSettings)
        )

        let profileBtn = makeProfileButton(
            target: vc,
            action: #selector(UIViewController.toolbarOpenProfile)
        )

        if vc is LibraryViewController {
            settingsBtn.hidesSharedBackground = true
            profileBtn.hidesSharedBackground = true
            vc.navigationItem.rightBarButtonItems = [settingsBtn, profileBtn]
            vc.navigationItem.leftBarButtonItem = nil
        } else {
            let bell = makeBellButton(
                target: vc,
                action: #selector(UIViewController.toolbarOpenNotifications)
            )
            let logo = UIBarButtonItem(customView: YouTubeLogoView())
            for item in [searchBtn, bell, logo] {
                item.hidesSharedBackground = true
            }
            vc.navigationItem.rightBarButtonItems = [searchBtn, bell]
            vc.navigationItem.leftBarButtonItem = logo
            vc.navigationItem.titleView = UIView()
        }
        NotificationCenter.default.addObserver(
            vc,
            selector: #selector(UIViewController.toolbarRefreshProfileButton),
            name: UserProfileStore.didUpdateNotification,
            object: nil
        )
    }

    private func makeProfileButton(target: AnyObject, action: Selector) -> UIBarButtonItem {
        let button = ProfileAvatarButton()
        button.refresh()
        button.addTarget(target, action: action, for: .touchUpInside)
        button.addTapFeedback()
        let holder = UIView(frame: CGRect(x: 0, y: 0, width: 30, height: 30))
        holder.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(button)
        NSLayoutConstraint.activate([
            holder.widthAnchor.constraint(equalToConstant: 30),
            holder.heightAnchor.constraint(equalToConstant: 30),
            button.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
        ])
        return UIBarButtonItem(customView: holder)
    }

    private func makeBellButton(target: AnyObject, action: Selector) -> UIBarButtonItem {
        let button = NotificationsBellButton()
        button.addTarget(target, action: action, for: .touchUpInside)
        button.addTapFeedback()
        return UIBarButtonItem(customView: button)
    }
}

// MARK: - UIViewController extension for toolbar actions

extension UIViewController {
    @objc
    func toolbarOpenSearch() {
        // System bar items expose no view to animate, so these three get the
        // haptic only; the custom bell/avatar buttons pop as well.
        Feedback.tap()
        let searchVC = ToolbarManager.shared.searchViewControllerFactory?()
        guard let searchVC else {
            assertionFailure("ToolbarManager search factory is not configured")
            return
        }
        navigationController?.pushViewController(searchVC, animated: true)
    }

    @objc
    func toolbarOpenNotifications() {
        NotificationsViewController.present(from: self)
    }

    @objc
    func toolbarOpenSettings() {
        Feedback.tap()
        let nav = RotatingNavigationController(rootViewController: SettingsViewController())
        nav.modalPresentationStyle = .pageSheet
        if #available(iOS 15, *) {
            if let sheet = nav.sheetPresentationController {
                sheet.detents = [.medium(), .large()]
                sheet.prefersGrabberVisible = true
            }
        }
        present(nav, animated: true)
    }

    @objc
    func toolbarOpenProfile() {
        guard OAuthClient.shared.isSignedIn else {
            showSignedOutSheet()
            return
        }
        Feedback.tap()
        var host: UIViewController?
        let sheet = AccountsSheet(
            close: { host?.dismiss(animated: true) },
            openSettings: { [weak self] in
                host?.dismiss(animated: true) { self?.toolbarOpenSettings() }
            },
            openJapanese: { [weak self] in
                host?.dismiss(animated: true) { self?.openJapaneseSettings() }
            })
        let controller = UIHostingController(rootView: sheet)
        host = controller
        controller.sheetPresentationController?.detents = [.medium(), .large()]
        controller.sheetPresentationController?.prefersGrabberVisible = true
        present(controller, animated: true)
    }

    func openJapaneseSettings() {
        let view = NavigationStack { JPSettingsView() }
            .environmentObject(WatchSession())
            .environmentObject(WordStore.shared)
            .environmentObject(Router())
        let controller = UIHostingController(rootView: view)
        controller.sheetPresentationController?.detents = [.large()]
        present(controller, animated: true)
    }

    @objc
    func toolbarRefreshProfileButton() {
        for item in navigationItem.rightBarButtonItems ?? [] {
            (item.customView as? ProfileAvatarButton)?.refresh()
            item.customView?.subviews.compactMap { $0 as? ProfileAvatarButton }.forEach { $0.refresh() }
        }
    }
}

// MARK: - AppDelegate helpers

extension AppDelegate {
    @objc
    func showAuth() {
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else {
                return
            }
            // A background fetch can start the app while the device is
            // locked, where "signed out" may just mean the keychain was
            // unreadable. Nobody is looking at the UI anyway — re-decide
            // once the app is actually shown.
            guard UIApplication.shared.applicationState != .background else {
                self?.deferredAuthPresentation = true
                AppLog.auth("sign-in deferred: app is in the background")
                return
            }
            let auth = AuthViewController()
            auth.onAuthorized = { [weak self] in
                UserProfileStore.shared.load()
                self?.showMain()
            }
            auth.onContinueAnonymously = { [weak self] in
                self?.showMain()
            }
            if let presented = window.rootViewController?.presentedViewController {
                presented.dismiss(animated: false) {
                    window.rootViewController = auth
                }
            } else {
                window.rootViewController = auth
            }
        }
    }
}

// MARK: - Profile Avatar Button

final class ProfileAvatarButton: UIButton {
    private let size: CGFloat = 30

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 30, height: 30))
        layer.cornerRadius = size / 2
        clipsToBounds = true
        contentMode = .scaleAspectFill
        imageView?.contentMode = .scaleAspectFill
        contentHorizontalAlignment = .center
        contentVerticalAlignment = .center
        setImage(defaultImage(), for: .normal)
        tintColor = ThemeManager.shared.isDark ? .white : .darkGray
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: size).isActive = true
        heightAnchor.constraint(equalToConstant: size).isActive = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refresh),
            name: ThemeManager.didChangeNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc
    func refresh() {
        tintColor = ThemeManager.shared.isDark ? .white : .darkGray
        if let avatar = UserProfileStore.shared.avatarImage {
            setImage(circular(avatar), for: .normal)
        } else {
            setImage(defaultImage(), for: .normal)
        }
    }

    /// The avatar cut into an exact circle of the button's size, filled without distortion, so the bar can
    /// never stretch it into an oval whatever frame it gives the button.
    private func circular(_ image: UIImage) -> UIImage {
        let side = size
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let out = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let rect = CGRect(x: 0, y: 0, width: side, height: side)
            UIBezierPath(ovalIn: rect).addClip()
            let source = image.size
            guard source.width > 0, source.height > 0 else { return }
            let scale = max(side / source.width, side / source.height)
            let w = source.width * scale
            let h = source.height * scale
            image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        return out.withRenderingMode(.alwaysOriginal)
    }

    override var intrinsicContentSize: CGSize { CGSize(width: size, height: size) }

    private func defaultImage() -> UIImage? {
        if let asset = UIImage(named: "icon_person_fill") {
            return asset
        }
        if #available(iOS 13, *) {
            let config = UIImage.SymbolConfiguration(pointSize: size, weight: .light)
            return UIImage(
                systemName: "person.circle.fill",
                withConfiguration: config
            )
        }
        let color = ThemeManager.shared.isDark ? UIColor.white : UIColor.darkGray
        return drawPersonPlaceholder(color: color)
    }

    private func drawPersonPlaceholder(color: UIColor) -> UIImage {
        let side = size
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { ctx in
            let cgCtx = ctx.cgContext
            color.setStroke()
            color.withAlphaComponent(0.25).setFill()
            cgCtx.setLineWidth(1.5)
            cgCtx.addEllipse(in: CGRect(x: 1, y: 1, width: side - 2, height: side - 2))
            cgCtx.drawPath(using: .fillStroke)
            color.setFill()
            let headR = side * 0.22
            let headRect = CGRect(
                x: side / 2 - headR,
                y: side * 0.2,
                width: headR * 2,
                height: headR * 2
            )
            cgCtx.fillEllipse(in: headRect)
            let bodyR = side * 0.32
            let bodyRect = CGRect(
                x: side / 2 - bodyR,
                y: side * 0.52,
                width: bodyR * 2,
                height: bodyR * 2
            )
            cgCtx.addEllipse(in: bodyRect)
            cgCtx.clip()
            cgCtx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
        .withRenderingMode(.alwaysOriginal)
    }
}
