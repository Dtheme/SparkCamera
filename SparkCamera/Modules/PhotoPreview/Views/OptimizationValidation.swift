//
//  OptimizationValidation.swift  
//  SparkCamera
//
//  预览页面重新设计效果验证
//

import UIKit

#if DEBUG
/// 预览页面优化效果验证工具
class OptimizationValidation {
    
    /// 验证不同比例图片的优化效果
    static func validateOptimizedLayout() -> ValidationReport {
        let testCases = generateTestCases()
        var results: [TestResult] = []
        
        for testCase in testCases {
            let result = validateSingleCase(testCase)
            results.append(result)
        }
        
        return ValidationReport(results: results)
    }
    
    /// 生成测试用例
    private static func generateTestCases() -> [ImageTestCase] {
        return [
            // 方形图片
            ImageTestCase(
                name: "方形图片",
                size: CGSize(width: 3024, height: 3024),
                category: .square,
                expectedUtilization: 0.80
            ),
            
            // 竖屏图片
            ImageTestCase(
                name: "9:16竖屏",
                size: CGSize(width: 2376, height: 4224), 
                category: .portrait,
                expectedUtilization: 0.75
            ),
            
            ImageTestCase(
                name: "4:3竖屏", 
                size: CGSize(width: 3024, height: 4032),
                category: .portrait,
                expectedUtilization: 0.75
            ),
            
            // 横屏图片
            ImageTestCase(
                name: "16:9横屏",
                size: CGSize(width: 4224, height: 2376),
                category: .landscape,
                expectedUtilization: 0.75
            ),
            
            // 超宽图片  
            ImageTestCase(
                name: "21:9超宽",
                size: CGSize(width: 6048, height: 2592),
                category: .ultraWide,
                expectedUtilization: 0.60
            )
        ]
    }
    
    /// 验证单个测试用例
    private static func validateSingleCase(_ testCase: ImageTestCase) -> TestResult {
        let screenSize = UIScreen.main.bounds.size
        let optimizedSize = calculateOptimizedSize(
            imageSize: testCase.size,
            screenSize: screenSize
        )
        
        let actualUtilization = calculateScreenUtilization(
            imageSize: optimizedSize,
            screenSize: screenSize
        )
        
        let isOptimal = actualUtilization >= testCase.expectedUtilization
        let improvement = actualUtilization / testCase.expectedUtilization
        
        return TestResult(
            testCase: testCase,
            optimizedSize: optimizedSize,
            actualUtilization: actualUtilization,
            isOptimal: isOptimal,
            improvement: improvement
        )
    }
    
    /// 计算优化后的尺寸
    private static func calculateOptimizedSize(imageSize: CGSize, screenSize: CGSize) -> CGSize {
        let imageAspectRatio = imageSize.width / imageSize.height
        let availableWidth = screenSize.width - 32
        let availableHeight = screenSize.height - 160
        
        switch imageAspectRatio {
        case 0.1...0.65: // 超高图片
            let width = min(availableWidth, availableWidth * 0.95)
            let height = min(width / imageAspectRatio, availableHeight * 0.9)
            return CGSize(width: width, height: height)
            
        case 0.65...0.85: // 标准竖屏
            let widthBasedHeight = availableWidth / imageAspectRatio
            if widthBasedHeight <= availableHeight * 0.85 {
                return CGSize(width: availableWidth * 0.9, height: widthBasedHeight)
            } else {
                return CGSize(width: availableHeight * 0.85 * imageAspectRatio, height: availableHeight * 0.85)
            }
            
        case 0.85...1.15: // 方形
            let maxDimension = min(availableWidth * 0.9, availableHeight * 0.8)
            if imageAspectRatio > 1 {
                return CGSize(width: maxDimension, height: maxDimension / imageAspectRatio)
            } else {
                return CGSize(width: maxDimension * imageAspectRatio, height: maxDimension)
            }
            
        case 1.15...2.5: // 标准横屏
            let widthBasedHeight = availableWidth / imageAspectRatio
            if widthBasedHeight <= availableHeight * 0.75 {
                return CGSize(width: availableWidth * 0.85, height: widthBasedHeight)
            } else {
                return CGSize(width: availableHeight * 0.75 * imageAspectRatio, height: availableHeight * 0.75)
            }
            
        case 2.5...10.0: // 超宽图片
            let height = min(availableHeight * 0.6, availableHeight * 0.8)
            let width = min(height * imageAspectRatio, availableWidth * 0.95)
            return CGSize(width: width, height: height)
            
        default:
            let widthBasedHeight = availableWidth / imageAspectRatio
            if widthBasedHeight <= availableHeight {
                return CGSize(width: availableWidth, height: widthBasedHeight)
            } else {
                return CGSize(width: availableHeight * imageAspectRatio, height: availableHeight)
            }
        }
    }
    
    /// 计算屏幕利用率
    private static func calculateScreenUtilization(imageSize: CGSize, screenSize: CGSize) -> CGFloat {
        let imageArea = imageSize.width * imageSize.height
        let reservedArea = screenSize.width * 160 // 预留底部操作区域
        let availableArea = (screenSize.width * screenSize.height) - reservedArea
        
        return imageArea / availableArea
    }
}

// MARK: - Data Models

/// 图片分类
enum ImageCategory {
    case square      // 方形
    case portrait    // 竖屏
    case landscape   // 横屏
    case ultraWide   // 超宽
}

/// 图片测试用例
struct ImageTestCase {
    let name: String
    let size: CGSize
    let category: ImageCategory
    let expectedUtilization: CGFloat
}

/// 测试结果
struct TestResult {
    let testCase: ImageTestCase
    let optimizedSize: CGSize
    let actualUtilization: CGFloat
    let isOptimal: Bool
    let improvement: CGFloat
    
    var description: String {
        let status = isOptimal ? "✅ 已优化" : "⚠️ 需调整"
        let improvementText = String(format: "%.1f%%", (improvement - 1.0) * 100)
        
        return """
        📐 \(testCase.name):
           尺寸: \(Int(optimizedSize.width))×\(Int(optimizedSize.height))
           利用率: \(String(format: "%.1f%%", actualUtilization * 100))
           改进度: \(improvementText)
           状态: \(status)
        """
    }
}

/// 验证报告
struct ValidationReport {
    let results: [TestResult]
    let timestamp: Date = Date()
    
    var overallScore: CGFloat {
        let optimalCount = results.filter { $0.isOptimal }.count
        return CGFloat(optimalCount) / CGFloat(results.count)
    }
    
    var averageUtilization: CGFloat {
        let total = results.reduce(0) { $0 + $1.actualUtilization }
        return total / CGFloat(results.count)
    }
    
    var description: String {
        var report = """
        📊 预览页面优化验证报告
        ================================
        📅 验证时间: \(DateFormatter.localizedString(from: timestamp, dateStyle: .short, timeStyle: .short))
        🎯 整体评分: \(String(format: "%.1f%%", overallScore * 100))
        📱 平均利用率: \(String(format: "%.1f%%", averageUtilization * 100))
        
        📋 详细结果:
        """
        
        for result in results {
            report += "\n\(result.description)\n"
        }
        
        report += """
        
        💡 优化建议:
        """
        
        let needsOptimization = results.filter { !$0.isOptimal }
        if needsOptimization.isEmpty {
            report += "\n✅ 所有图片比例都已得到良好优化！"
        } else {
            for result in needsOptimization {
                report += "\n• \(result.testCase.name): 需要进一步调整显示策略"
            }
        }
        
        return report
    }
}
#endif
