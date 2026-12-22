import { useState } from "react";
import { LAB_STORAGE_KEY, readLabs } from "../lib/lab-local";

const KEYS = {
  clinical: "ibd_web_clinical",
};

export default function DataExport() {
  const [msg, setMsg] = useState<string | null>(null);

  const collect = () => {
    // 走 lab-local 的容错读取：坏 JSON 不再让整个导出页抛异常
    const labs = readLabs().list;
    const clinical = JSON.parse(localStorage.getItem(KEYS.clinical) || "[]");
    return {
      exportedAt: new Date().toISOString(),
      source: "ibd-web",
      labs,
      clinical,
    };
  };

  const exportJson = () => {
    const blob = new Blob([JSON.stringify(collect(), null, 2)], {
      type: "application/json",
    });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = `ibders-export-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    setMsg("已导出 JSON");
  };

  const exportCsv = () => {
    const data = collect();
    const rows: string[] = ["type,date,name,value,unit,note"];
    for (const l of data.labs as Array<{
      date: string;
      items: Array<{ nameNorm: string; value: number; unit?: string }>;
    }>) {
      for (const it of l.items || []) {
        rows.push(
          `lab,${l.date},${it.nameNorm},${it.value},${it.unit ?? ""},`,
        );
      }
    }
    for (const c of data.clinical as Array<{
      kind: string;
      date: string;
      type: string;
      conclusion: string;
    }>) {
      rows.push(`clinical,${c.date},${c.type},,,${c.conclusion}`);
    }
    const blob = new Blob(["﻿" + rows.join("\n")], { type: "text/csv" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = `ibders-export-${new Date().toISOString().slice(0, 10)}.csv`;
    a.click();
    setMsg("已导出 CSV");
  };

  // exceljs 约 938 kB，改为点击「导出 Excel」时按需加载，避免进主 chunk（P2-11）
  const exportExcel = async () => {
    const data = collect();
    const labRows: Array<{
      date: string;
      nameNorm: string;
      value: number;
      unit?: string;
    }> = [];
    for (const l of data.labs as Array<{
      date: string;
      items: Array<{ nameNorm: string; value: number; unit?: string }>;
    }>) {
      for (const it of l.items || []) {
        labRows.push({
          date: l.date,
          nameNorm: it.nameNorm,
          value: it.value,
          unit: it.unit,
        });
      }
    }
    const clinicalRows = data.clinical as Array<{
      kind: string;
      date: string;
      type: string;
      conclusion: string;
    }>;

    // exceljs：无已知 critical 漏洞的 Excel 生成库（替代 SheetJS xlsx）
    const mod = await import("exceljs");
    const ExcelJS = mod.default ?? mod;
    const wb = new ExcelJS.Workbook();
    const labsSheet = wb.addWorksheet("labs");
    labsSheet.columns = [
      { header: "date", key: "date" },
      { header: "nameNorm", key: "nameNorm" },
      { header: "value", key: "value" },
      { header: "unit", key: "unit" },
    ];
    labRows.forEach((r) => labsSheet.addRow(r));
    const clinicalSheet = wb.addWorksheet("clinical");
    clinicalSheet.columns = [
      { header: "kind", key: "kind" },
      { header: "date", key: "date" },
      { header: "type", key: "type" },
      { header: "conclusion", key: "conclusion" },
    ];
    clinicalRows.forEach((r) => clinicalSheet.addRow(r));
    try {
      const buf = await wb.xlsx.writeBuffer();
      const blob = new Blob([buf], {
        type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      });
      const a = document.createElement("a");
      a.href = URL.createObjectURL(blob);
      a.download = `ibders-export-${new Date().toISOString().slice(0, 10)}.xlsx`;
      a.click();
      URL.revokeObjectURL(a.href);
      setMsg("已导出 Excel");
    } catch (e) {
      setMsg(`导出 Excel 失败：${String(e)}`);
    }
  };

  const importJson = (file: File | null) => {
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      try {
        const data = JSON.parse(String(reader.result));
        if (data.labs)
          localStorage.setItem(LAB_STORAGE_KEY, JSON.stringify(data.labs));
        if (data.clinical)
          localStorage.setItem(KEYS.clinical, JSON.stringify(data.clinical));
        setMsg("已导入到本机");
      } catch (e) {
        setMsg(`导入失败：${e}`);
      }
    };
    reader.readAsText(file);
  };

  const printSummary = () => {
    const data = collect();
    const w = window.open("", "_blank");
    if (!w) return;
    const safe = JSON.stringify(data, null, 2)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;");
    w.document.write(
      `<html><head><title>IBDers 就诊摘要</title></head><body><h1>IBDers 就诊摘要</h1><pre>${safe}</pre></body></html>`,
    );
    w.document.close();
    w.print();
    setMsg("已打开打印视图");
  };

  return (
    <div>
      <h1>数据 / 报告导出</h1>
      <p className="hint">
        JSON / CSV / Excel 导出 · 导入换机 · 摘要打印。数据默认仅本机。
      </p>
      <div className="card">
        <div className="row">
          <button onClick={exportJson}>导出 JSON</button>
          <button onClick={exportCsv}>导出 CSV</button>
          <button onClick={() => void exportExcel()}>导出 Excel</button>
          <button className="ghost" onClick={printSummary}>
            打印就诊摘要
          </button>
          <label>
            导入 JSON{" "}
            <input
              type="file"
              accept=".json"
              onChange={(e) => importJson(e.target.files?.[0] ?? null)}
            />
          </label>
        </div>
        {msg && <div className="msg">{msg}</div>}
      </div>
    </div>
  );
}
