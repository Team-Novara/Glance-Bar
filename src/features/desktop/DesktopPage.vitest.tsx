import { act, render, screen } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";

import * as monitor from "@/runtime/system/systemMonitorRuntime";

import { DesktopPage } from "./DesktopPage";

afterEach(() => {
  vi.restoreAllMocks();
  vi.useRealTimers();
});

it("displays observed downloads and returns to the resident card after an unconfirmed end", async () => {
  vi.useFakeTimers();
  vi.spyOn(monitor, "getDownloadMonitorSupport").mockReturnValue("available");
  vi.spyOn(monitor, "loadDownloadState").mockResolvedValue(undefined);
  const subscription = vi.spyOn(monitor, "onDownloadChanged").mockResolvedValue(() => {});
  const { container, unmount } = render(<DesktopPage />);
  const publish = (wirePayload: unknown) => {
    const payload = monitor.parseDownloadChangedPayload(wirePayload);
    if (payload) subscription.mock.calls[0]![0](payload);
  };
  const observation = {
    activeDownloads: 2,
    progress: null,
    progressAccuracy: "none",
    controllable: false,
    code: "available",
    checkedAt: Date.now(),
  } as const;

  await act(async () => publish({ ...observation, status: "active" }));
  expect(screen.getByText("2 downloads")).toBeInTheDocument();
  expect(screen.getByRole("progressbar")).not.toHaveAttribute("aria-valuenow");
  expect(screen.queryByRole("button", { name: /pause|resume|cancel/i })).not.toBeInTheDocument();

  act(() => publish({ ...observation, activeDownloads: 0, status: "ended_unknown" }));
  expect(screen.getByText("Outcome could not be confirmed")).toBeInTheDocument();
  await act(async () => {
    await vi.advanceTimersByTimeAsync(7_999);
  });
  expect(screen.getByText("Download ended")).toBeInTheDocument();
  await act(async () => {
    await vi.advanceTimersByTimeAsync(1);
  });
  expect(screen.queryByText("Download ended")).not.toBeInTheDocument();
  expect(container.querySelector(".product-status-icon-resident")).toBeInTheDocument();
  unmount();
});
