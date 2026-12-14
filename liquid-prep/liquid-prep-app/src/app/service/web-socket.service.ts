import { Inject, Injectable } from '@angular/core';
import {
  MatSnackBar,
  MatSnackBarConfig,
  MatSnackBarHorizontalPosition,
  MatSnackBarVerticalPosition,
} from '@angular/material/snack-bar';
import { LOCAL_STORAGE, SESSION_STORAGE, StorageService } from 'ngx-webstorage-service';
import { Observable, Subject, Subscription } from 'rxjs';
import { webSocket, WebSocketSubject } from 'rxjs/webSocket';

// Reconnect backoff: 1s, 2s, 4s, ... capped at RECONNECT_INTERVAL.
const RECONNECT_INTERVAL = 30000;
const RECONNECT_BASE_DELAY = 1000;

@Injectable({
  providedIn: 'root',
})
export class WebSocketService {
  private $socket: WebSocketSubject<any>;
  private $msgSubject = new Subject();
  private socketSubscription: Subscription;
  private reconnectTimer: ReturnType<typeof setTimeout> | null = null;
  private reconnectAttempts = 0;
  private wsUrl = '';
  $message: Observable<unknown>;
  constructor(
    private snackBar: MatSnackBar,
    @Inject(LOCAL_STORAGE) private localStorage: StorageService,
    @Inject(SESSION_STORAGE) private sessionStorage: StorageService
  ) {}

  /**
   * Backoff before the next reconnect attempt. Extracted as a pure function
   * of the attempt count so the schedule is easy to reason about/test.
   */
  static reconnectDelay(attempt: number): number {
    return Math.min(RECONNECT_BASE_DELAY * Math.pow(2, attempt), RECONNECT_INTERVAL);
  }

  private scheduleReconnect(): void {
    if (!this.wsUrl || this.reconnectTimer) {
      return;
    }
    const delayMs = WebSocketService.reconnectDelay(this.reconnectAttempts);
    this.reconnectAttempts++;
    console.log(`[Data Service] reconnecting to ${this.wsUrl} in ${delayMs}ms`);
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = null;
      this.openSocket(this.wsUrl);
    }, delayMs);
  }

  private getNewWebSocket(url: string) {
    return webSocket({
      url,
      openObserver: {
        next: () => {
          console.log(`[Data Service]: connected to ${url}`);
          this.reconnectAttempts = 0;
        },
      },
      // Fires on a clean close as well as after an error, which is exactly
      // the case retryWhen() alone misses: a server restart or network drop
      // completes the stream without erroring it.
      closeObserver: {
        next: () => {
          console.log('[Data Service]: connection closed');
          this.scheduleReconnect();
        },
      },
    });
  }

  /**
   * Create the socket (if needed) and the single display subscription that
   * surfaces incoming messages. Reconnecting replaces the old socket and
   * subscription instead of stacking a new one on top of the dead one.
   * The last request is deliberately NOT re-sent after a reconnect: a
   * WEB_REQUEST may have side effects on the sensor (calibrate, rename...).
   */
  private openSocket(url: string): void {
    if (this.socketSubscription) {
      this.socketSubscription.unsubscribe();
      this.socketSubscription = undefined;
    }
    if (this.$socket && !this.$socket.closed) {
      this.$socket.unsubscribe();
    }
    this.$socket = this.getNewWebSocket(url);
    this.socketSubscription = this.$socket.subscribe({
      next: (message) => {
        console.log(message);
        let msg = '';
        Object.keys(message).forEach((key) => {
          msg += `${key}: ${message[key]} | `;
        });
        this.showMessage(msg);
      },
      error: (err) => {
        console.error('Got error', err);
        // The subject is terminated after an error; the closeObserver may
        // not fire, so schedule the reconnect from here too (guarded
        // against double-scheduling in scheduleReconnect()).
        this.scheduleReconnect();
      },
      complete: () => {
        this.scheduleReconnect();
      },
    });
  }

  saveServers(servers: any) {
    this.localStorage.set('server-info', servers);
  }
  getServers() {
    return this.localStorage.get('server-info');
  }
  saveSensorData(data: any) {
    this.localStorage.set('sensor-data', data);
  }
  getSensorData() {
    return this.localStorage.get('sensor-data');
  }
  showMessage(
    msg: string,
    action: string = 'OK',
    horizontal: MatSnackBarHorizontalPosition = 'center',
    vertical: MatSnackBarVerticalPosition = 'bottom'
  ) {
    let config = new MatSnackBarConfig();
    config.verticalPosition = vertical;
    config.horizontalPosition = horizontal;
    config.duration = 5000;
    this.snackBar.open(msg, action, config);
  }
  connect2(cfg: { reconnect: boolean } = { reconnect: false }): void {
    if (!this.$socket || this.$socket.closed) {
      this.openSocket(this.wsUrl);
      this.$message = this.$socket.multiplex(
        () => ({ subscribe: 'LP' }),
        () => ({ unsubscribe: 'LP' }),
        (message) => message.type === 'LP'
      );
    }
  }
  connect(options) {
    // Retained for compatibility with older callers. Previously the
    // reconnect path called this with { reconnect: true } and no url,
    // which created a socket with an undefined endpoint.
    const url = (options && options.url) || this.wsUrl;
    this.wsUrl = url;
    this.$socket = webSocket({ ...options, url });
    return {
      subscribe: (params: any) => {
        const observableA = this.$socket.multiplex(
          () => params,
          () => ({ close: true }),
          (message: any) => {
            console.log(message);
            return message.requestId === params.requestId;
          }
        );
        return observableA;
      },
    };
  }
  wsConnect(ws: string) {
    this.wsUrl = ws;
    if (this.$socket && !this.$socket.closed && this.socketSubscription) {
      // Already connected (or connecting) to the requested endpoint.
      return;
    }
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
    this.openSocket(ws);
  }
  sendMsg(type: string, message: any) {
    if (!this.$socket || this.$socket.closed) {
      // Socket dropped (e.g. after sitting idle): reconnect instead of
      // multiplexing on a dead subject, which silently went nowhere and
      // forced an app reload. The subscription message is queued by the
      // WebSocketSubject until the new socket opens.
      this.wsConnect(this.wsUrl);
    }
    this.$message = this.$socket.multiplex(
      () => message,
      () => JSON.stringify({ unsubscribe: type }),
      (msg) => msg.type == type
    );
    // Previously the `message` payload object itself was passed as the
    // observer; use a real (no-op) observer. Incoming messages are shown
    // by the subscription created in openSocket().
    this.$message.subscribe({ next: () => {} });
  }
}
