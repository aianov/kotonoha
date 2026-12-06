import Foundation
import Security
import SwiftUI
import UIKit

/// Several Google accounts on one device, switched like in the YouTube app.
/// The active account keeps living in OAuthClient's keychain slot; the others wait here.
final class AccountVault: ObservableObject {
    static let shared = AccountVault()

    struct Account: Codable, Identifiable, Equatable {
        var id: String
        var name: String
        var avatarURL: String?
        var tokens: OAuthTokens

        static func == (a: Account, b: Account) -> Bool { a.id == b.id && a.name == b.name && a.avatarURL == b.avatarURL }
    }

    @Published private(set) var accounts: [Account] = []
    private let service = (Bundle.main.bundleIdentifier ?? "kotonoha") + ".accounts"

    private init() { accounts = load() }

    var activeID: String? { OAuthClient.shared.tokens?.refreshToken }

    /// Called when the profile of the signed in account is known.
    func rememberActive(name: String, avatarURL: String?) {
        guard let tokens = OAuthClient.shared.tokens else { return }
        if let i = accounts.firstIndex(where: { $0.id == tokens.refreshToken }) {
            accounts[i].name = name
            accounts[i].avatarURL = avatarURL ?? accounts[i].avatarURL
            accounts[i].tokens = tokens
        } else {
            accounts.append(Account(id: tokens.refreshToken, name: name, avatarURL: avatarURL, tokens: tokens))
        }
        save()
    }

    private func syncActiveTokens() {
        guard let tokens = OAuthClient.shared.tokens, let i = accounts.firstIndex(where: { $0.id == tokens.refreshToken }) else { return }
        accounts[i].tokens = tokens
        save()
    }

    func switchTo(_ account: Account) {
        guard account.id != activeID else { return }
        syncActiveTokens()
        OAuthClient.shared.tokens = account.tokens
        OAuthClient.shared.saveToKeychain(account.tokens)
        UserProfileStore.shared.clear()
        AppCache.shared.clearHomeFeed()
        UserProfileStore.shared.load()
        (UIApplication.shared.delegate as? AppDelegate)?.showMain()
    }

    func addAccount() {
        syncActiveTokens()
        (UIApplication.shared.delegate as? AppDelegate)?.showAuth()
    }

    func remove(_ account: Account) {
        accounts.removeAll { $0.id == account.id }
        save()
    }

    func signOutActive() {
        if let id = activeID { accounts.removeAll { $0.id == id } }
        save()
        OAuthClient.shared.signOut()
        UserProfileStore.shared.clear()
        AppCache.shared.clearHomeFeed()
        NotificationCenter.default.post(name: .userDidSignOut, object: nil)
        if let next = accounts.first {
            OAuthClient.shared.tokens = next.tokens
            OAuthClient.shared.saveToKeychain(next.tokens)
            UserProfileStore.shared.load()
            (UIApplication.shared.delegate as? AppDelegate)?.showMain()
        } else {
            (UIApplication.shared.delegate as? AppDelegate)?.showAuth()
        }
    }

    private func load() -> [Account] {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: "list", kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }

    private func save() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "list"]
        SecItemDelete(q as CFDictionary)
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// The account sheet behind the avatar: every account, the active one checked, add and sign out.
struct AccountsSheet: View {
    @ObservedObject var vault = AccountVault.shared
    let close: () -> Void
    let openSettings: () -> Void
    let openJapanese: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("Аккаунты") {
                    ForEach(vault.accounts) { account in
                        Button {
                            close()
                            vault.switchTo(account)
                        } label: {
                            HStack(spacing: 12) {
                                AsyncImage(url: account.avatarURL.flatMap(URL.init(string:))) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: {
                                    Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
                                }
                                .frame(width: 40, height: 40)
                                .clipShape(Circle())
                                Text(account.name).foregroundStyle(.primary)
                                Spacer()
                                if account.id == vault.activeID {
                                    Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                                }
                            }
                        }
                        .swipeActions {
                            if account.id != vault.activeID {
                                Button("Убрать", role: .destructive) { vault.remove(account) }
                            }
                        }
                    }
                    Button {
                        close()
                        vault.addAccount()
                    } label: {
                        Label("Добавить аккаунт", systemImage: "person.crop.circle.badge.plus")
                    }
                }
                Section {
                    Button { openJapanese() } label: { Label("Изучение языков и озвучка", systemImage: "character.book.closed") }
                    Button { openSettings() } label: { Label("Настройки", systemImage: "gearshape") }
                }
                Section {
                    Button("Выйти из этого аккаунта", role: .destructive) {
                        close()
                        vault.signOutActive()
                    }
                }
            }
            .navigationTitle("Аккаунт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово", action: close) } }
        }
    }
}
