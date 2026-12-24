import common from '@ohos.app.ability.common';
import wantAgent, { WantAgent } from '@ohos.app.ability.wantAgent';
import backgroundTaskManager from '@ohos.resourceschedule.backgroundTaskManager';
import { DiagnosticLog } from './DiagnosticLog';

export class BackgroundTransfer {
  private active: boolean = false;
  private context: common.UIAbilityContext;
  private tick: number = 0;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  async start(): Promise<void> {
    if (this.active) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: this.context.abilityInfo.bundleName,
            abilityName: this.context.abilityInfo.name,
          },
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(
        this.context,
        backgroundTaskManager.BackgroundMode.DATA_TRANSFER,
        agent,
      );
      this.active = true;
      DiagnosticLog.append(this.context.filesDir, 'background dataTransfer started');
    } catch (error) {
      DiagnosticLog.append(this.context.filesDir, `background dataTransfer start failed: ${String(error)}`);
    }
  }

  update(): void {
    if (!this.active) {
      return;
    }
    this.tick += 1;
    DiagnosticLog.append(this.context.filesDir, `background transfer keepalive tick=${this.tick}`);
  }

  async stop(): Promise<void> {
    if (!this.active) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.context);
      DiagnosticLog.append(this.context.filesDir, 'background dataTransfer stopped');
    } catch (error) {
      DiagnosticLog.append(this.context.filesDir, `background dataTransfer stop failed: ${String(error)}`);
    } finally {
      this.active = false;
    }
  }
}
