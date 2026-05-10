# MaJiang

Turtle WoW 1.12 可用的单机麻将插件。

## 安装路径

把整个 `MaJiang` 文件夹放到 Turtle WoW 的插件目录：

```text
TurtleWoW/Interface/AddOns/MaJiang
```

以当前目录结构为例，正确路径应该类似：

```text
TurtleWoW/
└── Interface/
    └── AddOns/
        └── MaJiang/
            ├── MaJiang.toc
            ├── MaJiang.lua
            ├── sound.ogg
            └── beep.ogg
```

不要多套一层目录。例如下面这种路径是错误的：

```text
TurtleWoW/Interface/AddOns/MaJiang-main/MaJiang
TurtleWoW/Interface/AddOns/MaJiang/MaJiang
```

## 使用方法

1. 进入角色选择界面。
2. 点击左下角 `AddOns`。
3. 勾选 `MaJiang`。
4. 进入游戏后输入：

```text
/mj
```

也可以使用：

```text
/majiang
```

## 兼容性

这个版本按 Turtle WoW / WoW 1.12 插件环境调整，`MaJiang.toc` 使用：

```text
## Interface: 11200
```
