// Range, lit ou efface un secret comme le fait l'app, sans jamais ouvrir de fenêtre : trousseau <ecrire|lire|effacer>
import Foundation
import Security

SecKeychainSetUserInteractionAllowed(false)
let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "essai.trousseau", kSecAttrAccount: "essai"]
#if DEUX
let version = "deux"
#else
let version = "une"
#endif
var status: OSStatus
switch CommandLine.arguments.last {
case "ecrire":
    status = SecItemAdd(item.merging([kSecValueData: Data("secret".utf8)]) { $1 } as CFDictionary, nil)
case "effacer":
    status = SecItemDelete(item as CFDictionary)
default:
    var result: CFTypeRef?
    status = SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
    if status == errSecSuccess, result as? Data != Data("secret".utf8) { status = errSecDecode }
}
print("Version \(version), \(CommandLine.arguments.last ?? "") : \(status)")
exit(status == errSecSuccess ? 0 : 1)
