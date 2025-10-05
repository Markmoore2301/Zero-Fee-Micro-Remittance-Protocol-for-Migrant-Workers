import { describe, expect, it, beforeEach } from "vitest";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const worker1 = accounts.get("wallet_1")!;
const worker2 = accounts.get("wallet_2")!;
const recipient1 = accounts.get("wallet_3")!;

describe("MicroRemit Protocol Tests", () => {
  
  beforeEach(() => {
    simnet.setEpoch("3.0");
  });

  describe("Worker Registration", () => {
    it("should register a worker successfully", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("US")],
        worker1
      );
      expect(result).toBeOk(Cl.bool(true));
    });

    it("should prevent duplicate worker registration", () => {
      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("US")],
        worker1
      );

      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("US")],
        worker1
      );
      expect(result).toBeErr(Cl.uint(105)); // err-already-exists
    });

    it("should retrieve worker info after registration", () => {
      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("MX")],
        worker1
      );

      const { result } = simnet.callReadOnlyFn(
        "ZeroFee_Microremittance",
        "get-worker-info",
        [Cl.principal(worker1)],
        worker1
      );

      expect(result).toBeSome(
        Cl.tuple({
          verified: Cl.bool(true),
          "country-code": Cl.stringAscii("MX"),
          "registration-time": Cl.uint(0),
          "total-sent": Cl.uint(0),
          "total-received": Cl.uint(0),
          "reputation-score": Cl.uint(100)
        })
      );
    });
  });

  describe("Recipient Registration", () => {
    it("should register a recipient successfully", () => {
      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("US")],
        worker1
      );

      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-recipient",
        [Cl.principal(recipient1), Cl.stringAscii("PH")],
        worker1
      );
      expect(result).toBeOk(Cl.bool(true));
    });

    it("should prevent unverified worker from registering recipient", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-recipient",
        [Cl.principal(recipient1), Cl.stringAscii("PH")],
        worker1
      );
      expect(result).toBeErr(Cl.uint(110)); // err-verification-failed
    });

    it("should prevent worker from registering themselves as recipient", () => {
      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("US")],
        worker1
      );

      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-recipient",
        [Cl.principal(worker1), Cl.stringAscii("PH")],
        worker1
      );
      expect(result).toBeErr(Cl.uint(108)); // err-invalid-recipient
    });
  });

  describe("Remittance Creation", () => {
    beforeEach(() => {
      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("US")],
        worker1
      );

      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-recipient",
        [Cl.principal(recipient1), Cl.stringAscii("PH")],
        worker1
      );
    });

    it("should create a remittance request successfully", () => {
      const amount = 2000000; // 2 STX

      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "create-remittance",
        [
          Cl.principal(recipient1),
          Cl.uint(amount),
          Cl.stringAscii("USD")
        ],
        worker1
      );
      expect(result).toBeOk(Cl.uint(1)); // request-id 1
    });

    it("should reject remittance below minimum amount", () => {
      const amount = 500000; // 0.5 STX (below minimum)

      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "create-remittance",
        [
          Cl.principal(recipient1),
          Cl.uint(amount),
          Cl.stringAscii("USD")
        ],
        worker1
      );
      expect(result).toBeErr(Cl.uint(104)); // err-invalid-amount
    });

    it("should update worker total sent after remittance", () => {
      const amount = 2000000;

      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "create-remittance",
        [
          Cl.principal(recipient1),
          Cl.uint(amount),
          Cl.stringAscii("USD")
        ],
        worker1
      );

      const { result } = simnet.callReadOnlyFn(
        "ZeroFee_Microremittance",
        "get-worker-info",
        [Cl.principal(worker1)],
        worker1
      );

      const workerInfo = result.value as any;
      expect(workerInfo.data["total-sent"]).toStrictEqual(Cl.uint(amount));
    });
  });

  describe("Remittance Processing", () => {
    beforeEach(() => {
      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("US")],
        worker1
      );

      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-recipient",
        [Cl.principal(recipient1), Cl.stringAscii("PH")],
        worker1
      );

      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "create-remittance",
        [
          Cl.principal(recipient1),
          Cl.uint(2000000),
          Cl.stringAscii("USD")
        ],
        worker1
      );
    });

    it("should process remittance successfully", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "process-remittance",
        [Cl.principal(worker1), Cl.uint(1)],
        worker1
      );
      expect(result).toBeOk(Cl.bool(true));
    });

    it("should prevent processing same remittance twice", () => {
      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "process-remittance",
        [Cl.principal(worker1), Cl.uint(1)],
        worker1
      );

      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "process-remittance",
        [Cl.principal(worker1), Cl.uint(1)],
        worker1
      );
      expect(result).toBeErr(Cl.uint(105)); // err-already-exists
    });
  });

  describe("Currency Pool Management", () => {
    it("should initialize currency pool", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "initialize-currency-pool",
        [Cl.stringAscii("GBP"), Cl.uint(800000)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));
    });

    it("should prevent non-owner from initializing pool", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "initialize-currency-pool",
        [Cl.stringAscii("GBP"), Cl.uint(800000)],
        worker1
      );
      expect(result).toBeErr(Cl.uint(100)); // err-owner-only
    });

    it("should add liquidity to existing pool", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "add-liquidity",
        [Cl.stringAscii("USD"), Cl.uint(10000000)],
        worker1
      );
      expect(result).toBeOk(Cl.bool(true));
    });

    it("should calculate exchange amount correctly", () => {
      const { result } = simnet.callReadOnlyFn(
        "ZeroFee_Microremittance",
        "calculate-exchange-amount",
        [Cl.uint(1000000), Cl.stringAscii("EUR")],
        worker1
      );
      expect(result).toBeOk(Cl.uint(900000)); // EUR rate is 0.9
    });
  });

  describe("Protocol Stats", () => {
    it("should retrieve protocol statistics", () => {
      const { result } = simnet.callReadOnlyFn(
        "ZeroFee_Microremittance",
        "get-protocol-stats",
        [],
        worker1
      );

      expect(result).toBeOk(
        Cl.tuple({
          active: Cl.bool(true),
          "total-remittances": Cl.uint(0),
          "total-volume": Cl.uint(0),
          "current-batch": Cl.uint(0),
          "pool-balance": Cl.uint(0)
        })
      );
    });
  });

  describe("Protocol Toggle", () => {
    it("should allow owner to pause protocol", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "toggle-protocol",
        [],
        deployer
      );
      expect(result).toBeOk(Cl.bool(false)); // Protocol paused
    });

    it("should prevent operations when protocol is paused", () => {
      simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "toggle-protocol",
        [],
        deployer
      );

      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "register-worker",
        [Cl.stringAscii("US")],
        worker1
      );
      expect(result).toBeErr(Cl.uint(102)); // err-unauthorized
    });
  });

  describe("Batch Processing", () => {
    it("should process batch successfully by owner", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "process-batch",
        [Cl.uint(0)],
        deployer
      );
      expect(result).toBeOk(Cl.bool(true));
    });

    it("should prevent non-owner from processing batch", () => {
      const { result } = simnet.callPublicFn(
        "ZeroFee_Microremittance",
        "process-batch",
        [Cl.uint(0)],
        worker1
      );
      expect(result).toBeErr(Cl.uint(100)); // err-owner-only
    });
  });
});