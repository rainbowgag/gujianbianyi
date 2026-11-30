# gujianbianyi

AX6（显示为 Redmi AX9000）与 JCG Q30 PRO（显示为 Redmi AX6000）的
OpenWrt 固件自动编译、发布与在线升级编排仓库。

目标更新源：

```text
http://3.flysub.org:25532
```

目录：

```text
scripts/  构建、发布、清理、更新源脚本
configs/  机型配置增量
panel/    最小管理面板
```

日常操作：

```bash
bash scripts/01-update-sources.sh
bash scripts/02-build-ax6.sh
bash scripts/03-build-q30.sh
bash scripts/07-build-pwc-ipk.sh
bash scripts/04-deploy.sh
bash scripts/05-cleanup.sh
```

构建产物会先写入 `artifacts/<model>/<version>/`，发布脚本再原子化写入
`/var/www/openwrt-firmware`，不会修改 VPS 上原有的 ASMR Docker 服务和目录。
