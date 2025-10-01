import { describe, expect, it } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const user1 = accounts.get("wallet_1")!;
const user2 = accounts.get("wallet_2")!;
const licensee = accounts.get("wallet_3")!;

describe("Patent Pool Payment Manager", () => {
  
  describe("Pool Initialization", () => {
    it("initializes with correct default values", () => {
      const { result } = simnet.callReadOnlyFn(
        "patent-pool-payment",
        "get-pool-status",
        [],
        deployer
      );

      expect(result).toBeTrupleContaining({
        active: Cl.bool(true),
        "total-patents": Cl.uint(0),
        "total-members": Cl.uint(0),
        "current-cycle": Cl.uint(0),
        "total-revenue": Cl.uint(0),
        "treasury-balance": Cl.uint(0),
        "admin-fee": Cl.uint(5)
      });
    });
  });

  describe("Patent Registration", () => {
    it("allows user to register a new patent", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("AI Algorithm Patent"), Cl.uint(30)],
        user1
      );

      expect(result).toBeOk(Cl.uint(1));
    });

    it("prevents duplicate patent registration", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("First Patent"), Cl.uint(25)],
        user1
      );

      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Duplicate Patent"), Cl.uint(30)],
        user2
      );

      expect(result).toBeErr(Cl.uint(102)); // err-already-exists
    });

    it("rejects invalid royalty share percentage", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(2), Cl.stringAscii("Invalid Share"), Cl.uint(150)],
        user1
      );

      expect(result).toBeErr(Cl.uint(106)); // err-invalid-share
    });

    it("creates member record on first patent", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Test Patent"), Cl.uint(40)],
        user1
      );

      const { result } = simnet.callReadOnlyFn(
        "patent-pool-payment",
        "get-member-info",
        [Cl.principal(user1)],
        user1
      );

      expect(result).toBeSome(
        Cl.tuple({
          "patent-count": Cl.uint(1),
          "total-share": Cl.uint(40),
          "total-earned": Cl.uint(0),
          "joined-cycle": Cl.uint(0),
          active: Cl.bool(true)
        })
      );
    });
  });

  describe("Payment Processing", () => {
    it("processes licensing payment successfully", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Tech Patent"), Cl.uint(50)],
        user1
      );

      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "make-payment",
        [Cl.uint(1), Cl.uint(1000000)],
        licensee
      );

      expect(result).toBeOk(Cl.uint(0));
    });

    it("updates treasury after payment", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Patent"), Cl.uint(50)],
        user1
      );

      simnet.callPublicFn(
        "patent-pool-payment",
        "make-payment",
        [Cl.uint(1), Cl.uint(1000000)],
        licensee
      );

      const { result } = simnet.callReadOnlyFn(
        "patent-pool-payment",
        "get-pool-status",
        [],
        deployer
      );

      const status = result as any;
      expect(status.data["treasury-balance"].value).toBeGreaterThan(0n);
    });

    it("rejects payment for non-existent patent", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "make-payment",
        [Cl.uint(999), Cl.uint(100000)],
        licensee
      );

      expect(result).toBeErr(Cl.uint(101)); // err-not-found
    });

    it("rejects zero amount payment", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Patent"), Cl.uint(50)],
        user1
      );

      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "make-payment",
        [Cl.uint(1), Cl.uint(0)],
        licensee
      );

      expect(result).toBeErr(Cl.uint(105)); // err-invalid-amount
    });
  });

  describe("Distribution Cycle Management", () => {
    it("allows owner to advance cycle", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "advance-cycle",
        [],
        deployer
      );

      expect(result).toBeOk(Cl.uint(1));
    });

    it("prevents non-owner from advancing cycle", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "advance-cycle",
        [],
        user1
      );

      expect(result).toBeErr(Cl.uint(100)); // err-owner-only
    });

    it("records cycle distribution data", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Patent"), Cl.uint(50)],
        user1
      );

      simnet.callPublicFn(
        "patent-pool-payment",
        "make-payment",
        [Cl.uint(1), Cl.uint(1000000)],
        licensee
      );

      simnet.callPublicFn("patent-pool-payment", "advance-cycle", [], deployer);

      const { result } = simnet.callReadOnlyFn(
        "patent-pool-payment",
        "get-cycle-distribution",
        [Cl.uint(0)],
        deployer
      );

      expect(result).toBeSome();
    });
  });

  describe("Distribution Claims", () => {
    it("allows member to claim distribution", () => {
      // Setup: register patent, make payment, advance cycle, calculate distribution
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Patent"), Cl.uint(50)],
        user1
      );

      simnet.callPublicFn(
        "patent-pool-payment",
        "make-payment",
        [Cl.uint(1), Cl.uint(1000000)],
        licensee
      );

      simnet.callPublicFn("patent-pool-payment", "advance-cycle", [], deployer);

      simnet.callPublicFn(
        "patent-pool-payment",
        "calculate-distribution",
        [Cl.principal(user1), Cl.uint(0)],
        deployer
      );

      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "claim-distribution",
        [Cl.uint(0)],
        user1
      );

      expect(result).toBeOk();
    });

    it("prevents duplicate claims", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Patent"), Cl.uint(50)],
        user1
      );

      simnet.callPublicFn(
        "patent-pool-payment",
        "make-payment",
        [Cl.uint(1), Cl.uint(1000000)],
        licensee
      );

      simnet.callPublicFn("patent-pool-payment", "advance-cycle", [], deployer);

      simnet.callPublicFn(
        "patent-pool-payment",
        "calculate-distribution",
        [Cl.principal(user1), Cl.uint(0)],
        deployer
      );

      simnet.callPublicFn(
        "patent-pool-payment",
        "claim-distribution",
        [Cl.uint(0)],
        user1
      );

      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "claim-distribution",
        [Cl.uint(0)],
        user1
      );

      expect(result).toBeErr(Cl.uint(108)); // err-already-claimed
    });
  });

  describe("Admin Functions", () => {
    it("allows owner to set admin fee", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "set-admin-fee",
        [Cl.uint(10)],
        deployer
      );

      expect(result).toBeOk(Cl.uint(10));
    });

    it("rejects admin fee above 20%", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "set-admin-fee",
        [Cl.uint(25)],
        deployer
      );

      expect(result).toBeErr(Cl.uint(105)); // err-invalid-amount
    });

    it("allows owner to toggle pool status", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "toggle-pool-status",
        [],
        deployer
      );

      expect(result).toBeOk(Cl.bool(false));
    });

    it("prevents non-owner from using admin functions", () => {
      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "set-admin-fee",
        [Cl.uint(10)],
        user1
      );

      expect(result).toBeErr(Cl.uint(100)); // err-owner-only
    });
  });

  describe("Patent Deactivation", () => {
    it("allows owner to deactivate their patent", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Patent"), Cl.uint(50)],
        user1
      );

      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "deactivate-patent",
        [Cl.uint(1)],
        user1
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it("prevents non-owner from deactivating patent", () => {
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Patent"), Cl.uint(50)],
        user1
      );

      const { result } = simnet.callPublicFn(
        "patent-pool-payment",
        "deactivate-patent",
        [Cl.uint(1)],
        user2
      );

      expect(result).toBeErr(Cl.uint(104)); // err-unauthorized
    });
  });

  describe("Multiple Members Distribution", () => {
    it("distributes payments correctly among multiple members", () => {
      // User1 registers patent with 30% share
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(1), Cl.stringAscii("Patent 1"), Cl.uint(30)],
        user1
      );

      // User2 registers patent with 70% share
      simnet.callPublicFn(
        "patent-pool-payment",
        "register-patent",
        [Cl.uint(2), Cl.stringAscii("Patent 2"), Cl.uint(70)],
        user2
      );

      // Licensee makes payments
      simnet.callPublicFn(
        "patent-pool-payment",
        "make-payment",
        [Cl.uint(1), Cl.uint(1000000)],
        licensee
      );

      // Advance cycle
      simnet.callPublicFn("patent-pool-payment", "advance-cycle", [], deployer);

      // Calculate distributions
      const dist1 = simnet.callPublicFn(
        "patent-pool-payment",
        "calculate-distribution",
        [Cl.principal(user1), Cl.uint(0)],
        deployer
      );

      const dist2 = simnet.callPublicFn(
        "patent-pool-payment",
        "calculate-distribution",
        [Cl.principal(user2), Cl.uint(0)],
        deployer
      );

      expect(dist1.result).toBeOk();
      expect(dist2.result).toBeOk();
    });
  });
});