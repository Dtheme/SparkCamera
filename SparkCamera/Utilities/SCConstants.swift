import UIKit

/// 全局常量
public enum SCConstants {
    static let guideColor = UIColor { $0.userInterfaceStyle == .dark ?
        UIColor(red: 0.49, green: 0.81, blue: 0.76, alpha: 1) : UIColor(red: 0.13, green: 0.41, blue: 0.42, alpha: 1) }
    static let background = UIColor(white: 0.035, alpha: 1)
    static let panel = UIColor(white: 0.105, alpha: 1)
    static let secondary = UIColor(white: 0.72, alpha: 1)

    static func animate(_ changes: @escaping () -> Void) {
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2,
                       delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
                       animations: changes)
    }

    // MARK: - Colors
    /// 主题色 #FAB800
    public static let themeColor = UIColor(red: 0xFA/255.0, green: 0xB8/255.0, blue: 0x00/255.0, alpha: 1.0)
    /// 成功提示颜色 #30A14C
    public static let successColor = UIColor(red: 0x30/255.0, green: 0xA1/255.0, blue: 0x4C/255.0, alpha: 1.0)
    /// 警告提示颜色 #E8493A
    public static let warningColor = UIColor(red: 0xE8/255.0, green: 0x49/255.0, blue: 0x3A/255.0, alpha: 1.0)
}
