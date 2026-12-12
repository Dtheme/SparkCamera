import UIKit

/// 滤镜模板
public struct SCFilterTemplate {
    /// 滤镜名称
    public let name: String
    /// 滤镜类型
    public let type: FilterType
    /// 滤镜参数
    public let parameters: FilterParameters
    
    /// 滤镜类型
    public enum FilterType {
        case original           // 原图
        case fujiFilm          // 富士胶片
        case polaroid          // 拍立得
        case blackAndWhite     // 黑白
        case vintage           // 复古
        case dreamy            // 梦幻
        case cinematic         // 电影胶片
        case retroBlue         // 复古蓝调
        case softFocus         // 软焦
        case japaneseStyle     // 日系清新
        case polarizing        // 偏振滤镜
        case custom            // 自定义
    }
    
    /// 滤镜参数
    public struct FilterParameters: Equatable {
        // 基础参数
        var brightness: CGFloat = 0.0     // 亮度 (-1.0 to 1.0)
        var contrast: CGFloat = 1.0       // 对比度 (0.0 to 4.0)
        var saturation: CGFloat = 1.0     // 饱和度 (0.0 to 2.0)
        var exposure: CGFloat = 0.0       // 曝光 (-4.0 to 4.0)
        var highlights: CGFloat = 1.0     // 高光 (0.0 to 1.0)
        var shadows: CGFloat = 0.0        // 阴影 (0.0 to 1.0)
        var grain: CGFloat = 0.0          // 颗粒感 (0.0 to 1.0)
        var sharpness: CGFloat = 0.0      // 锐度 (0.0 to 4.0)
        var blur: CGFloat = 0.0           // 模糊 (0.0 to 30.0)
        var glow: CGFloat = 0.0           // 光晕 (0.0 to 1.0)
        var edgeStrength: CGFloat = 0.0   // 边缘强度 (0.0 to 5.0)
        
        // RGB 参数
        var red: CGFloat = 1.0            // 红色通道
        var green: CGFloat = 1.0          // 绿色通道
        var blue: CGFloat = 1.0           // 蓝色通道
        
        // All looks are reproducible from the same controls as user-saved presets.
        // 富士胶片 · 清透暗部、暖色中调，控制明亮肤色中的红色。
        static let fujiFilm = FilterParameters(
            contrast: 1.58, saturation: 1.3, highlights: 0.58, shadows: 0.42,
            grain: 0.24, sharpness: 0.4, red: 1.1, green: 1.04, blue: 0.9
        )

        // 拍立得 · 暖白相纸、抬高黑位和淡粉色中调。
        static let polaroid = FilterParameters(
            brightness: 0.04, contrast: 1.04, saturation: 0.9, highlights: 0.42, shadows: 0.76,
            grain: 0.34, blur: 0.3, red: 1.16, green: 0.98, blue: 0.86
        )

        // 黑白 · 中间调对比与细节分离，保留黑白两端的层次。
        static let blackAndWhite = FilterParameters(
            contrast: 2.45, saturation: 0, highlights: 0.88, shadows: 0.16,
            grain: 0.34, sharpness: 0.8
        )

        // 复古 · 古铜色中调、低饱和和较粗的纸面颗粒。
        static let vintage = FilterParameters(
            contrast: 1.48, saturation: 0.68, exposure: -0.3, highlights: 0.23, shadows: 0.72,
            grain: 0.52, red: 1.28, green: 1.03, blue: 0.68
        )

        // 梦幻 · 浅紫高光和扩散光晕，保留主体轮廓。
        static let dreamy = FilterParameters(
            contrast: 1.12, saturation: 0.9, exposure: -0.1, highlights: 0.45, shadows: 0.56,
            glow: 0.68, red: 1.1, green: 0.94, blue: 1.12
        )

        // 电影 · 青色暗部与偏暖肤色，压低中间调形成纵深。
        static let cinematic = FilterParameters(
            contrast: 3.2, saturation: 0.92, exposure: -0.4, highlights: 0.32, shadows: 0.72,
            grain: 0.2, sharpness: 0.4, red: 1.2, green: 0.96, blue: 0.92
        )

        // 蓝调 · 暮色蓝，降低暖色饱和度，保持夜景暗部可读。
        static let retroBlue = FilterParameters(
            contrast: 1.5, saturation: 0.79, exposure: -0.3, highlights: 0.46, shadows: 0.27,
            grain: 0.22, red: 0.84, green: 1.02, blue: 1.29
        )

        // 柔焦 · 温和降低微反差，避免大面积的泛白光晕。
        static let softFocus = FilterParameters(
            contrast: 1.08, saturation: 0.92, highlights: 0.65, shadows: 0.36,
            blur: 1.2, glow: 0.14, red: 1.05, green: 1, blue: 0.94
        )

        // 日系清新 · 偏青的明亮中间调、干净的边缘与低饱和色。
        static let japaneseStyle = FilterParameters(
            contrast: 1.03, saturation: 0.78, highlights: 0.63, shadows: 0.94,
            red: 0.93, green: 1.07, blue: 1.07
        )

        // 偏振滤镜 · 用局部对比和自然色浓度模拟视觉效果。
        static let polarizing = FilterParameters(
            contrast: 1.47, saturation: 1.42, exposure: -0.1, highlights: 0.64, shadows: 0.22,
            sharpness: 0.4, edgeStrength: 0.4, red: 0.94, green: 1.04, blue: 1.12
        )
    }

    // MARK: - 从参数字典构造模板
    public static func customTemplate(name: String, parameters: [String: Float]) -> SCFilterTemplate {
        var p = FilterParameters()
        p.brightness = CGFloat(parameters["亮度"] ?? 0.0)
        p.contrast = CGFloat(parameters["对比度"] ?? 1.0)
        p.saturation = CGFloat(parameters["饱和度"] ?? 1.0)
        p.exposure = CGFloat(parameters["曝光"] ?? 0.0)
        p.highlights = CGFloat(parameters["高光"] ?? 1.0)
        p.shadows = CGFloat(parameters["阴影"] ?? 0.0)
        p.grain = CGFloat(parameters["颗粒感"] ?? 0.0)
        p.sharpness = CGFloat(parameters["锐度"] ?? 0.0)
        p.blur = CGFloat(parameters["模糊"] ?? 0.0)
        p.glow = CGFloat(parameters["光晕"] ?? 0.0)
        p.edgeStrength = CGFloat(parameters["边缘强度"] ?? 0.0)
        p.red = CGFloat(parameters["红色"] ?? 1.0)
        p.green = CGFloat(parameters["绿色"] ?? 1.0)
        p.blue = CGFloat(parameters["蓝色"] ?? 1.0)
        return SCFilterTemplate(name: name, type: .custom, parameters: p)
    }
    
    // MARK: - 预设滤镜模板
    static let templates: [SCFilterTemplate] = [
        SCFilterTemplate(
            name: "原图",
            type: .original,
            parameters: FilterParameters()
        ),
        SCFilterTemplate(
            name: "富士胶片",
            type: .fujiFilm,
            parameters: FilterParameters.fujiFilm
        ),
        SCFilterTemplate(
            name: "拍立得",
            type: .polaroid,
            parameters: FilterParameters.polaroid
        ),
        SCFilterTemplate(
            name: "黑白",
            type: .blackAndWhite,
            parameters: FilterParameters.blackAndWhite
        ),
        SCFilterTemplate(
            name: "复古",
            type: .vintage,
            parameters: FilterParameters.vintage
        ),
        SCFilterTemplate(
            name: "梦幻",
            type: .dreamy,
            parameters: FilterParameters.dreamy
        ),
        SCFilterTemplate(
            name: "电影",
            type: .cinematic,
            parameters: FilterParameters.cinematic
        ),
        SCFilterTemplate(
            name: "蓝调",
            type: .retroBlue,
            parameters: FilterParameters.retroBlue
        ),
        SCFilterTemplate(
            name: "柔焦",
            type: .softFocus,
            parameters: FilterParameters.softFocus
        ),
        SCFilterTemplate(
            name: "日系清新",
            type: .japaneseStyle,
            parameters: FilterParameters.japaneseStyle
        ),
        SCFilterTemplate(
            name: "偏振滤镜",
            type: .polarizing,
            parameters: FilterParameters.polarizing
        )
    ]
    
    // MARK: - 应用滤镜
    public func toParameters() -> [String: Float] {
        return [
            "亮度": Float(parameters.brightness),
            "对比度": Float(parameters.contrast),
            "饱和度": Float(parameters.saturation),
            "曝光": Float(parameters.exposure),
            "高光": Float(parameters.highlights),
            "阴影": Float(parameters.shadows),
            "颗粒感": Float(parameters.grain),
            "锐度": Float(parameters.sharpness),
            "模糊": Float(parameters.blur),
            "光晕": Float(parameters.glow),
            "边缘强度": Float(parameters.edgeStrength),
            "红色": Float(parameters.red),
            "绿色": Float(parameters.green),
            "蓝色": Float(parameters.blue)
        ]
    }
    
}
