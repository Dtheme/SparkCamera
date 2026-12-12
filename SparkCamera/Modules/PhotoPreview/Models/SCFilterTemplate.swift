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
        var blur: CGFloat = 0.0           // 模糊 (0.0 to 2.0)
        var glow: CGFloat = 0.0           // 光晕 (0.0 to 1.0)
        var edgeStrength: CGFloat = 0.0   // 边缘强度 (0.0 to 1.0)
        
        // RGB 参数
        var red: CGFloat = 1.0            // 红色通道
        var green: CGFloat = 1.0          // 绿色通道
        var blue: CGFloat = 1.0           // 蓝色通道
        
        // 预设模板
        static let fujiFilm = FilterParameters(
            brightness: -0.05,     // 轻微降低亮度，增加胶片感
            contrast: 1.35,        // 增加对比度，突出色彩层次
            saturation: 1.25,      // 降低饱和度，避免过度鲜艳
            exposure: -0.15,       // 降低曝光，增加富士特有的暗调
            highlights: 0.25,      // 降低高光，避免过曝
            shadows: 0.7,          // 提升阴影，增加细节 
            grain: 0.25,          // 增加颗粒感，模拟胶片质感
            sharpness: 0.9,       // 降低锐化，更柔和
            glow: 0.15,           // 添加轻微光晕，增加胶片感
            red: 1.15,            // 增强红色，富士特征
            green: 0.95,          // 降低绿色，避免过度艳丽
            blue: 0.9             // 降低蓝色，温暖色调
        )
        
        static let polaroid = FilterParameters(
            brightness: 0.1,
            contrast: 1.2,
            saturation: 0.9,
            exposure: -0.2,
            highlights: 0.4,
            shadows: 0.3,
            grain: 0.15,
            blur: 0.5,
            red: 1.15,
            green: 1.1,
            blue: 0.9
        )
        
        static let blackAndWhite = FilterParameters(
            brightness: -0.1,
            contrast: 2.0,
            saturation: 0.0,
            exposure: -0.1,
            highlights: 0.5,
            shadows: 0.4,
            grain: 0.15,
            sharpness: 1.3,
            red: 1.0,
            green: 1.0,
            blue: 1.0
        )
        
        static let vintage = FilterParameters(
            brightness: -0.1,
            contrast: 1.3,
            saturation: 0.8,
            exposure: -0.25,
            highlights: 0.3,
            shadows: 0.6,
            grain: 0.35,
            red: 1.2,
            green: 0.95,
            blue: 0.85
        )
        
        static let dreamy = FilterParameters(
            brightness: 0.1,
            contrast: 1.15,
            saturation: 1.0,
            exposure: 0.0,
            highlights: 0.2,
            shadows: 0.4,
            blur: 0.6,
            glow: 0.7,
            red: 1.05,
            green: 1.0,
            blue: 1.05
        )
        
        static let cinematic = FilterParameters(
            brightness: 0.0,
            contrast: 1.75,
            saturation: 1.1,
            exposure: -0.15,
            highlights: 0.4,
            shadows: 0.3,
            grain: 0.25,
            sharpness: 1.3,
            red: 0.9,
            green: 1.0,
            blue: 1.15
        )
        
        static let retroBlue = FilterParameters(
            brightness: -0.1,
            contrast: 1.6,
            saturation: 0.85,
            exposure: 0.0,
            highlights: 0.3,
            shadows: 0.5,
            grain: 0.2,
            red: 0.85,
            green: 0.95,
            blue: 1.2
        )
        
        static let softFocus = FilterParameters(
            brightness: 0.1,
            contrast: 1.2,
            saturation: 0.95,
            exposure: -0.25,
            highlights: 0.4,
            shadows: 0.6,
            blur: 0.75,
            glow: 0.8,
            red: 1.05,
            green: 1.0,
            blue: 1.0
        )
        
        static let japaneseStyle = FilterParameters(
            brightness: 0.05,      // 降低亮度，避免过曝
            contrast: 1.05,        // 降低对比度，使画面更柔和
            saturation: 0.85,      // 降低饱和度，增加日系感
            exposure: -0.1,        // 降低曝光，避免过亮
            highlights: 0.2,       // 降低高光，避免过曝
            shadows: 0.5,          // 提升阴影，增加细节
            grain: 0.15,          // 增加一点颗粒感
            sharpness: 0.6,       // 降低锐化，更柔和
            blur: 0.3,            // 增加模糊，更梦幻
            glow: 0.2,            // 降低光晕，更自然
            red: 0.92,            // 降低红色，避免偏黄
            green: 1.02,          // 轻微提升绿色
            blue: 1.05            // 增加蓝色，冷色调
        )
        
        static let polarizing = FilterParameters(
            brightness: -0.05,      // 轻微降低亮度，避免过曝
            contrast: 1.5,          // 显著增加对比度，增强纹理细节
            saturation: 1.3,        // 增加饱和度，使颜色更鲜艳
            exposure: -0.1,         // 轻微降低曝光，减少反光
            highlights: 0.3,        // 降低高光，减少眩光
            shadows: 0.6,           // 提升阴影细节
            grain: 0.0,            // 不需要颗粒感
            sharpness: 1.5,        // 增加锐度，增强细节
            blur: 0.0,             // 不需要模糊
            glow: 0.0,             // 不需要光晕
            edgeStrength: 0.3,     // 增加边缘强度，增强纹理
            red: 0.9,              // 降低红色，避免偏色
            green: 1.1,            // 增加绿色，增强自然色
            blue: 1.4              // 显著增加蓝色，增强天空色彩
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
