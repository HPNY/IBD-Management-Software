import React, { Component, type ErrorInfo, type ReactNode } from "react";
import ReactDOM from "react-dom/client";
import { BrowserRouter, Link, useLocation } from "react-router-dom";
import App from "./App";
import "./styles.css";

interface BoundaryState {
  message: string | null;
}

/**
 * 类组件错误边界：任一页面渲染抛错时兜底，避免整页白屏。
 * 已知边界：不捕获事件处理器 / 异步回调 / 边界自身抛出的错误。
 */
class ErrorBoundary extends Component<{ children: ReactNode }, BoundaryState> {
  state: BoundaryState = { message: null };

  static getDerivedStateFromError(error: unknown): BoundaryState {
    return { message: error instanceof Error ? error.message : String(error) };
  }

  componentDidCatch(error: unknown, info: ErrorInfo): void {
    console.error("[IBDers] 页面渲染失败", error, info.componentStack);
  }

  private reset = (): void => this.setState({ message: null });

  render(): ReactNode {
    if (this.state.message === null) return this.props.children;
    return (
      <div className="card">
        <h2>页面加载失败</h2>
        <div className="msg err">{this.state.message}</div>
        <p className="hint">可能是本机数据损坏或新版本资源未加载完整，可尝试重新加载。</p>
        <div className="row">
          <button onClick={() => window.location.reload()}>重新加载</button>
          <Link className="tab" to="/" onClick={this.reset}>
            返回首页
          </Link>
        </div>
      </div>
    );
  }
}

/** 路由变化即重建边界：否则切走再切回仍是兜底页 */
function Root() {
  const location = useLocation();
  return (
    <ErrorBoundary key={location.pathname}>
      <App />
    </ErrorBoundary>
  );
}

ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <BrowserRouter>
      <Root />
    </BrowserRouter>
  </React.StrictMode>,
);
