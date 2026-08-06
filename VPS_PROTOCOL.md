# Agent工作区管家 · VPS 部署协议

## 部署位置
- 远端: `/opt/agent-workspace-governance/workflows/auto_v1/`
- 权限: `ubuntu:ubuntu`
- 无 systemd、无 nginx、无公网端口

## 同步方式
本地 `<project_root>\workflows\auto_v1\` → scp/tar → VPS 同路径

## 禁止
- 借用综合对账系统或彩票系统的 VPS 目录
- 在 `/opt/lottery` 或 `/opt/reconciliation` 下放本项目的文件
- 对本项目开 systemd 服务或 nginx 反代

## 状态文件
- VERSION: 版本号
- DEPLOYMENT_STATE.json: 部署状态
- 以本地为准，VPS 为镜像
