// swift-tools-version: 6.0
import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "DatabaseKit",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [
        // 唯一对外 library。DatabaseKit 内部 `@_exported import GRDB`（见 DatabaseKit.swift），
        // 下游只需依赖 DatabaseKit 一个包 + `import DatabaseKit` 一句,就同时拿到：
        //   - @DatabaseTable / @PrimaryKey / @Column / @Ignore 宏
        //   - DatabaseRegistry、TableSchema 等运行时辅助
        //   - GRDB 全部顶层符号（Database、DatabaseQueue、DatabasePool、Row、
        //     DatabaseMigrator、FetchableRecord、PersistableRecord、TableRecord、Column…）
        .library(name: "DatabaseKit", targets: ["DatabaseKit"]),
    ],
    dependencies: [
        // 与主项目一致；swift-collections 等其它包同样是 602.0.0 系列
        .package(url: "https://github.com/swiftlang/swift-syntax", from: "602.0.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        // 编译器插件：真正的 macro 实现
        .macro(
            name: "DatabaseKitMacros",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            ]
        ),
        // 对外库：宏声明 + 运行时辅助类型 + @_exported import GRDB
        .target(
            name: "DatabaseKit",
            dependencies: [
                "DatabaseKitMacros",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        // 单元测试
        .testTarget(
            name: "DatabaseKitTests",
            dependencies: [
                "DatabaseKitMacros",
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacrosTestSupport", package: "swift-syntax"),
            ]
        ),
    ]
)
