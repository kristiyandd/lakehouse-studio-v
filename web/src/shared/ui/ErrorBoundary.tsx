import { Component } from "react";
import type { ReactNode } from "react";

import { Link } from "../router/navigation";
import { paths } from "../router/routes";

interface State {
  failed: boolean;
}

export class ErrorBoundary extends Component<{ children: ReactNode }, State> {
  override state: State = { failed: false };

  static getDerivedStateFromError(): State {
    return { failed: true };
  }

  override render() {
    if (this.state.failed) {
      return (
        <div role="alert" className="notice notice-error">
          <p>
            This view could not be shown. Reload the page, or{" "}
            <Link to={paths.sources()}>go back to the sources list</Link>.
          </p>
        </div>
      );
    }
    return this.props.children;
  }
}
