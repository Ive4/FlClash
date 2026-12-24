export interface CoreListenInfo {
  active: boolean;
  socketPath: string;
  token: string;
  ctlPath: string;
}

export const startCore: (
  socketPath: string,
  token: string,
  ctlPath: string
) => number;
export const getListenInfo: () => CoreListenInfo;
export const stopCore: () => void;
export const releaseMemory: () => boolean;
export const stopTun: () => boolean;
export const prepareFdReceiver: (fdSockPath: string) => number;
export const waitForAdoptedFd: (timeoutMs: number) => Promise<number>;
export const cancelFdReceiver: () => void;
export const sendTunFd: (fdSockPath: string, tunFd: number) => number;
