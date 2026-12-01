import type { HubEvent } from "@/entities";

import {
  onMediaSessionChanged,
  type MediaSessionChangedPayload,
} from "../../../runtime/system/systemMonitorRuntime";
import { loadTauriMediaSessionStatus, getTauriInvoke } from "../../../runtime/tauri/tauriRuntime";
import { MEDIA_DISPLAY_WINDOW_MS, formatMediaTime } from "../../../shared/lib/mediaTime";
import { createProviderShell } from "../../core/providerShell";
import type { HubProvider, HubProviderCapability, HubProviderMetadata } from "../../core/types";

const PROVIDER_ID = "real-media-session-provider";
const MEDIA_EVENT_ID = `${PROVIDER_ID}-media-observation`;
const POLL_FALLBACK_MS = 30_000;

function mediaPayloadToEvent(payload: MediaSessionChangedPayload): HubEvent {
  const createdAt = payload.checkedAt || Date.now();
  const expiresAt = payload.available ? createdAt + MEDIA_DISPLAY_WINDOW_MS : createdAt;

  return {
    id: MEDIA_EVENT_ID,
    type: "media",
    source: "media",
    origin: "system",
    createdAt,
    expiresAt,
    progress: payload.progress,
    payload: {
      available: payload.available,
      controllable: payload.controllable,
      playbackStatus: payload.playbackStatus,
      progress: payload.progress,
      positionMs: payload.positionMs,
      durationMs: payload.durationMs,
      title: payload.title,
      artist: payload.artist,
    },
    metadata: {
      timeLabel: formatMediaTime(payload.positionMs, payload.durationMs),
      code: payload.code,
    },
  };
}

export function createRealMediaSessionProvider(): HubProvider {
  let unlisten: (() => void) | undefined;
  let listenerGeneration = 0;
  let lastPublishedCheckedAt: number | undefined;

  const metadata: HubProviderMetadata = {
    id: PROVIDER_ID,
    name: "Media Session Provider",
    kind: "media",
    version: "1.0.0",
    mock: false,
  };

  const capability: HubProviderCapability = {
    id: "media",
    kind: "media",
    origin: "real",
    support: getTauriInvoke() ? "preflight" : "unsupported",
  };

  return createProviderShell({
    metadata,
    capabilities: [capability],

    start(handle) {
      const generation = ++listenerGeneration;
      lastPublishedCheckedAt = undefined;
      capability.support = getTauriInvoke() ? "preflight" : "unsupported";

      const publishObservation = (
        payload: MediaSessionChangedPayload,
        source: "initial" | "event",
      ) => {
        if (generation !== listenerGeneration) {
          return;
        }
        if (
          lastPublishedCheckedAt !== undefined &&
          (source === "initial"
            ? payload.checkedAt <= lastPublishedCheckedAt
            : payload.checkedAt < lastPublishedCheckedAt)
        ) {
          return;
        }
        lastPublishedCheckedAt = payload.checkedAt;
        if (payload.code === "unsupported") {
          capability.support = "unsupported";
        } else if (payload.code !== "provider-failed" && payload.code !== "sta-timeout") {
          // An idle player registry still supports observation. A transient read
          // failure leaves the last confirmed capability in place.
          capability.support = "available";
        }
        handle.emit([mediaPayloadToEvent(payload)]);
      };

      // Fetch the current state once so we don't wait for the next
      // change event before the bar knows about an already-playing
      // session.
      loadTauriMediaSessionStatus()
        .then((result) => {
          if (!result.ok || !result.status) {
            return;
          }
          publishObservation(result.status, "initial");
        })
        .catch(() => {
          // Initial fetch failed — non-critical, the listener below will
          // catch future changes.
        });

      // Note: we deliberately do NOT dedup by content hash here. The Rust
      // media thread already debounces its own emits (it only fires on
      // real changes plus the 20s keepalive + post-action force-emit),
      // so adding a frontend hash on top of that caused the play/pause
      // icon to lag the actual session state.
      onMediaSessionChanged((payload) => {
        publishObservation(payload, "event");
      })
        .then((unlistenFn) => {
          if (generation !== listenerGeneration) {
            unlistenFn();
            return;
          }
          unlisten = unlistenFn;
        })
        .catch(() => {
          if (generation === listenerGeneration) {
            handle.markDegraded();
          }
        });
    },

    stop() {
      listenerGeneration += 1;
      unlisten?.();
      unlisten = undefined;
    },
  });
}

// Re-export the polling fallback so consumers (tests, future stages)
// can drive the provider without the live Tauri bridge.
export const REAL_MEDIA_SESSION_FALLBACK_POLL_MS = POLL_FALLBACK_MS;
