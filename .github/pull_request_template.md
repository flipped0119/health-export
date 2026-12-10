## 变更说明

<!-- 做了什么、为什么。关联 issue：Closes #xxx -->

## 影响范围

- [ ] HealthExportCore
- [ ] HealthKit 适配 / 同步 / 目标端
- [ ] App（iOS / iPadOS / macOS / watchOS）
- [ ] CI / 工程配置

## 检查清单

- [ ] 已补单元测试（正常路径、失败/取消路径、边界条件），使用内存实现或 `URLProtocol` mock
- [ ] 本地 `bash ci/run_all_tests.sh` 通过
- [ ] 无 `try!` / `as!` / `fatalError()` / `preconditionFailure()` / `Dictionary(uniqueKeysWithValues:)`
- [ ] 持久化 `Codable` 改动向前/向后兼容（新字段有默认值，枚举未知值安全降级）
- [ ] 涉及 TCC 框架时 Info.plist 已声明 `NS*UsageDescription`
- [ ] 未提交 `.xcodeproj`、签名文件、密钥、内网地址、个人路径
- [ ] 单个源文件不超过 600 行

## 测试说明

<!-- 跑了哪些测试、真机/模拟器验证情况 -->
