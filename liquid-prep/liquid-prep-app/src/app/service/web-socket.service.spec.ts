import { TestBed } from '@angular/core/testing';

import { WebSocketService } from './web-socket.service';

describe('WebSocketService', () => {
  let service: WebSocketService;

  beforeEach(() => {
    TestBed.configureTestingModule({});
    service = TestBed.inject(WebSocketService);
  });

  it('should be created', () => {
    expect(service).toBeTruthy();
  });

  it('reconnect delay should back off exponentially and cap at 30s', () => {
    // Regression test for issue #55 (websocket drops and never reconnects):
    // a dropped connection must be retried promptly at first, then with
    // increasing delays, without spinning in a tight loop forever.
    expect(WebSocketService.reconnectDelay(0)).toBe(1000);
    expect(WebSocketService.reconnectDelay(1)).toBe(2000);
    expect(WebSocketService.reconnectDelay(2)).toBe(4000);
    expect(WebSocketService.reconnectDelay(3)).toBe(8000);
    expect(WebSocketService.reconnectDelay(4)).toBe(16000);
    expect(WebSocketService.reconnectDelay(5)).toBe(30000);
    expect(WebSocketService.reconnectDelay(10)).toBe(30000);
  });
});
