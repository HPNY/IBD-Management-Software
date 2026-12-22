import { View, Text } from "@tarojs/components";
import Taro from "@tarojs/taro";
import { getAppUserId } from "../../lib/api";
import { exportBackupText, importBackupText } from "../../lib/local_data";
import "./index.scss";

export default function Index() {
  const uid = getAppUserId();
  // switchTab 返回 Promise：显式补失败提示，避免导航失败被静默吞掉。
  const go = (url: string) => {
    void Taro.switchTab({ url }).catch((e: unknown) => {
      void Taro.showToast({ title: String(e), icon: "none" });
    });
  };
  // P1-7：B 方案（导出/导入）在小程序侧闭环。小程序无文件选择器，剪贴板是唯一可行通道。
  const exportData = () => {
    const text = exportBackupText();
    void Taro.setClipboardData({ data: text })
      .then(() => Taro.showToast({ title: "已复制备份 JSON", icon: "none" }))
      .catch((e: unknown) => Taro.showToast({ title: String(e), icon: "none" }));
  };
  const importData = () => {
    // Taro 3.x 的 showModal.Option 类型未声明 editable / placeholderText（微信 2.17.1+ 已支持），
    // 这里显式断言，避免升级 Taro 后类型漂移掩盖真实能力。
    const options = {
      title: "导入本机数据",
      editable: true,
      placeholderText: "粘贴 ibders.backup.v2 JSON",
      success: (res: { confirm?: boolean; content?: string }) => {
        if (!res.confirm) return;
        const content = res.content ?? "";
        const r = importBackupText(content);
        if (!r.ok) {
          void Taro.showToast({ title: r.reason, icon: "none" });
          return;
        }
        void Taro.showToast({
          title: `新增 ${r.added} / 跳过 ${r.skipped}`,
          icon: "none",
        });
      },
    } as unknown as Parameters<typeof Taro.showModal>[0];
    void Taro.showModal(options);
  };
  return (
    <View className="page">
      <View className="hero">
        <Text className="title">IBDers 小程序</Text>
        <Text className="sub">轻量入口 · 病历仍在 App 本机</Text>
        <Text className="uid">标识 {uid.slice(0, 12)}…</Text>
      </View>
      <View className="cards">
        <View className="card" onClick={() => go("/pages/labs/index")}>
          <Text className="card-title">检验查看</Text>
          <Text className="card-sub">最近指标</Text>
        </View>
        <View className="card" onClick={() => go("/pages/checkin/index")}>
          <Text className="card-title">简化打卡</Text>
          <Text className="card-sub">腹痛 / 排便 / 整体</Text>
        </View>
        <View className="card" onClick={() => go("/pages/summary/index")}>
          <Text className="card-title">就诊摘要</Text>
          <Text className="card-sub">分享给医生</Text>
        </View>
        <View className="card" onClick={exportData}>
          <Text className="card-title">导出数据</Text>
          <Text className="card-sub">复制 JSON 备份</Text>
        </View>
        <View className="card" onClick={importData}>
          <Text className="card-title">导入数据</Text>
          <Text className="card-sub">粘贴 JSON 恢复</Text>
        </View>
      </View>
    </View>
  );
}
