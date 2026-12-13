// Linux-only stand-in for the Keychain calls LiveClient makes, backed by memory. Never shipped.
@_exported import FoundationNetworking
import Foundation

public typealias OSStatus = Int32
public typealias CFTypeRef = AnyObject
public typealias CFDictionary = [String: Any]
public let errSecSuccess: OSStatus = 0
public let errSecItemNotFound: OSStatus = -25300
public let kSecClass = "class", kSecClassGenericPassword = "genp", kSecAttrService = "svce", kSecAttrAccount = "acct"
public let kSecReturnData = "r_Data", kSecValueData = "v_Data", kSecAttrAccessible = "pdmn"
public let kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly = "cku"

nonisolated(unsafe) private var items: [String: Data] = [:]
private func key(_ q: CFDictionary) -> String { "\(q[kSecAttrService] ?? "")/\(q[kSecAttrAccount] ?? "")" }

public func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    guard let data = items[key(query)] else { return errSecItemNotFound }
    result?.pointee = data as AnyObject
    return errSecSuccess
}
@discardableResult public func SecItemDelete(_ query: CFDictionary) -> OSStatus {
    items[key(query)] == nil ? errSecItemNotFound : { items[key(query)] = nil; return errSecSuccess }()
}
@discardableResult public func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    items[key(attributes)] = attributes[kSecValueData] as? Data
    return errSecSuccess
}
