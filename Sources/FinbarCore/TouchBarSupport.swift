import Foundation

/// Knows which Macs have a Touch Bar.
public enum TouchBarSupport {
    /// MacBook Pro models with a Touch Bar (2016–2022).
    public static let models: Set<String> = [
        "MacBookPro13,2", "MacBookPro13,3",                                       // 2016
        "MacBookPro14,2", "MacBookPro14,3",                                       // 2017
        "MacBookPro15,1", "MacBookPro15,2", "MacBookPro15,3", "MacBookPro15,4",   // 2018–2019
        "MacBookPro16,1", "MacBookPro16,2", "MacBookPro16,3", "MacBookPro16,4",   // 2019–2020
        "MacBookPro17,1",                                                         // 13-inch M1, 2020
        "Mac14,7",                                                                // 13-inch M2, 2022
    ]

    public static func hasTouchBar(model: String) -> Bool {
        models.contains(model)
    }

    /// The model identifier, such as `MacBookPro16,1`.
    public static func currentModel() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "unknown" }
        return String(cString: buffer)
    }
}
