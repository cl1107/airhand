# Airhand iOS · 非官方 AltStore Classic 源

将此 URL 添加到 AltStore Classic 的 Sources：

```text
https://raw.githubusercontent.com/cl1107/airhand/refs/heads/altstore-source/source.json
```

只列出 [Airhand 上游 GitHub Release](https://github.com/sqlpxc/airhand/releases) 的 iOS IPA，不重新打包、不签名、不镜像安装包，也与 personal/desktop 的桌面改动无关。

之前手动导入过 IPA 的用户：保留已有 Airhand，用相同 Apple ID／签名团队，在新源的 Airhand 页面安装一次以关联更新。不要先删除旧应用，签名身份不同或不能覆盖时先停下并备份。AltServer 和 AltStore Classic 的正常签名刷新要求仍适用。

## 索引验证

`verify-release.py` 使用 Python 3.11+，输入官方发布 JSON 和本地下载的官方 IPA。仅在 GitHub SHA-256、长度、主包与扩展的 bundle ID/版本、最低系统、权限及描述符合预期，且版本未回退时输出新的 JSON。它不执行或安装 IPA，也不做任何网络或 GitHub 写入。新版权限变化或已索引版本被替换时，保留旧源，人工审核。

```bash
python3 verify-release.py release.json official.ipa --previous source.json > source.next.json
```
