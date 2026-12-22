import Foundation

enum StorageKeys {
    static let selectedThemeID = "selectedThemeID"
}

func currentThemeID() -> String {
    UserDefaults.standard.string(forKey: StorageKeys.selectedThemeID) ?? "Sky"
}

func setThemeID(_ value: String) {
    UserDefaults.standard.set(value, forKey: StorageKeys.selectedThemeID)
}
