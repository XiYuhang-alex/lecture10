# local_store（课堂作业十：本地数据存储）

第 12 周课堂作业十的实践工程：`shared_preferences` 记忆主题、`sqflite` 存备忘录、`File` 导出 JSON。

## 功能

- **主题记忆**：AppBar 右侧按钮切换深浅色，重启后保持（`shared_preferences`，读取时带默认值兜底）。
- **备忘录 CRUD**：新增 / 编辑 / 删除（二次确认）/ 置顶，列表按「置顶优先 + 更新时间倒序」排序。
- **搜索**：标题或内容模糊匹配（`where ... LIKE ?`，参数化防注入），无匹配时给友好空态提示。
- **导出**：菜单「导出 JSON 到应用文档目录」，SnackBar 提示条数与路径。

## 运行

```bash
flutter pub get
flutter run -d windows      # Windows 首次构建插件需开启系统「开发人员模式」
```

Windows / Linux / macOS 桌面端必须使用 FFI 实现，代码里已处理：

```dart
sqfliteFfiInit();
databaseFactory = databaseFactoryFfi;
```

## 目录

```
lib/main.dart   数据库初始化与建表、备注模型、列表页、编辑页、主题控制器、导出
```

## 表结构

```sql
CREATE TABLE notes(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  body TEXT,
  pinned INT DEFAULT 0,
  updatedAt TEXT
)
```

## 说明

- 红线：工程不存任何凭据，不落明文密码。
- 桌面端 `SharedPreferences.getInstance()` 是异步的，`main()` 里先 `await` 再 `runApp`，避免 build 阶段读到空值。
- AI 辅助完成，全部经 Windows 桌面实跑验证。
