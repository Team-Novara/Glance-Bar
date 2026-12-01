import { Clipboard } from "lucide-react";

import type { DesktopClipboardState } from "@/entities";
import { getDesktopStatusTemplateChromeCopy } from "@/entities/status/config";

import { DesktopStatusTemplateFrame } from "./DesktopStatusTemplateFrame";
import { GuestSourceHealthIndicator } from "./GuestSourceHealthIndicator";

type ClipboardStatusTemplateProps = {
  state: DesktopClipboardState;
};

export function ClipboardStatusTemplate({ state }: ClipboardStatusTemplateProps) {
  const copy = getDesktopStatusTemplateChromeCopy();
  return (
    <>
      <div className="product-status-icon product-status-icon-clipboard" aria-hidden="true">
        <Clipboard size={20} strokeWidth={2.2} />
        <GuestSourceHealthIndicator sourceHealth={state.sourceHealth} />
      </div>
      <DesktopStatusTemplateFrame
        eyebrow={copy.clipboardEyebrow}
        title={state.title}
        subtitle={state.subtitle}
      />
    </>
  );
}
