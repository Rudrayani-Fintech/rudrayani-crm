import { afterAll, beforeAll, describe, expect, it } from "vitest";
import request from "supertest";
import { createApp } from "../src/app";
import { pool } from "../src/config/db";
import { hashPassword } from "../src/services/auth-service";

/**
 * Regression for "I assigned customers to an agent but they don't show up on
 * the agent's mobile/web": an admin's POST /allocations/assign (and
 * /assign-field-agent) must be immediately visible through the agent's own
 * GET /worklist and GET /worklist/:id -- and must vanish for the previous
 * holder on reassignment. Seeds customers directly (no import) so it is
 * independent of the import pipeline.
 */
const app = createApp();
const PASSWORD = "Secret@123";
const ADMIN_PHONE = "7970000001";
const AGENT1_PHONE = "7970000002";
const AGENT2_PHONE = "7970000003";
const FIELD_PHONE = "7970000004";

let agencyId: string;
let companyId: string;
let adminToken: string;
let agent1Token: string;
let agent2Token: string;
let fieldToken: string;
let agent1Id: string;
let agent2Id: string;
let fieldId: string;
const customerIds: string[] = [];

const login = async (phone: string): Promise<string> =>
  (await request(app).post("/api/auth/login").send({ phone, password: PASSWORD })).body.access_token;

const worklist = async (token: string, query = "") =>
  request(app).get(`/api/worklist${query}`).set("Authorization", `Bearer ${token}`);

beforeAll(async () => {
  const agency = await pool.query("INSERT INTO agencies (name) VALUES ('Alloc Visibility Agency') RETURNING id");
  agencyId = agency.rows[0].id;
  const company = await pool.query(
    "INSERT INTO companies (agency_id, name) VALUES ($1, 'Alloc Visibility NBFC') RETURNING id",
    [agencyId],
  );
  companyId = company.rows[0].id;

  const hash = await hashPassword(PASSWORD);
  const mk = async (name: string, phone: string, flags: string, designation: string) =>
    (
      await pool.query(
        `INSERT INTO users (agency_id, full_name, phone, password_hash, ${flags}, designation)
         VALUES ($1, $2, $3, $4, true, $5) RETURNING id`,
        [agencyId, name, phone, hash, designation],
      )
    ).rows[0].id as string;
  await mk("AV Admin", ADMIN_PHONE, "is_agency_admin", "agency_admin");
  agent1Id = await mk("AV Agent One", AGENT1_PHONE, "is_telecaller", "telecaller");
  agent2Id = await mk("AV Agent Two", AGENT2_PHONE, "is_telecaller", "telecaller");
  fieldId = await mk("AV Field Agent", FIELD_PHONE, "is_field_agent", "field_agent");

  for (let i = 1; i <= 3; i++) {
    const c = await pool.query(
      `INSERT INTO customers (company_id, loan_number, customer_name, mobile_number, due_amount, bucket, product)
       VALUES ($1, $2, $3, $4, 1000, '0-30', 'TestProduct') RETURNING id`,
      [companyId, `AV-00${i}`, `AV Customer ${i}`, `980000010${i}`],
    );
    customerIds.push(c.rows[0].id);
  }

  adminToken = await login(ADMIN_PHONE);
  agent1Token = await login(AGENT1_PHONE);
  agent2Token = await login(AGENT2_PHONE);
  fieldToken = await login(FIELD_PHONE);
});

afterAll(async () => {
  await pool.query("DELETE FROM allocation_logs WHERE customer_id = ANY($1)", [customerIds]);
  await pool.query("DELETE FROM customers WHERE company_id = $1", [companyId]);
  await pool.query("DELETE FROM users WHERE agency_id = $1", [agencyId]);
  await pool.query("DELETE FROM companies WHERE id = $1", [companyId]);
  await pool.query("DELETE FROM agencies WHERE id = $1", [agencyId]);
});

describe("assignment is reflected in the agent's own worklist", () => {
  it("agent sees nothing before any assignment", async () => {
    const res = await worklist(agent1Token);
    expect(res.status).toBe(200);
    expect(res.body.total).toBe(0);
    expect(res.body.assigned_total).toBe(0);
  });

  it("assigned customers appear for the agent with correct data", async () => {
    const assign = await request(app)
      .post("/api/allocations/assign")
      .set("Authorization", `Bearer ${adminToken}`)
      .send({ customer_ids: [customerIds[0], customerIds[1]], agent_id: agent1Id });
    expect(assign.status).toBe(200);
    expect(assign.body.assigned).toBe(2);

    const res = await worklist(agent1Token);
    expect(res.body.total).toBe(2);
    expect(res.body.assigned_total).toBe(2);
    expect(res.body.customers.map((c: { loan_number: string }) => c.loan_number).sort()).toEqual(["AV-001", "AV-002"]);
    for (const c of res.body.customers) {
      expect(c.is_primary_for_me).toBe(true);
      expect(c.assigned_agent_name).toBe("AV Agent One");
    }

    // The single-customer endpoint (mobile detail screen) agrees.
    const one = await request(app)
      .get(`/api/worklist/${customerIds[0]}`)
      .set("Authorization", `Bearer ${agent1Token}`);
    expect(one.status).toBe(200);
    expect(one.body.customer.loan_number).toBe("AV-001");

    // Other agents see none of it.
    expect((await worklist(agent2Token)).body.total).toBe(0);
  });

  it("a customer assigned to someone else is 404 for a different agent", async () => {
    const res = await request(app)
      .get(`/api/worklist/${customerIds[0]}`)
      .set("Authorization", `Bearer ${agent2Token}`);
    expect(res.status).toBe(404);
  });

  it("filters hide customers from `total` but never from `assigned_total`", async () => {
    await pool.query("UPDATE customers SET bucket = '31-60' WHERE id = $1", [customerIds[1]]);
    const res = await worklist(agent1Token, "?bucket=0-30");
    expect(res.body.total).toBe(1);
    expect(res.body.assigned_total).toBe(2);
  });

  it("reassigning moves the customer: gone for the old agent, present for the new one", async () => {
    const noReason = await request(app)
      .post("/api/allocations/assign")
      .set("Authorization", `Bearer ${adminToken}`)
      .send({ customer_ids: [customerIds[0]], agent_id: agent2Id });
    expect(noReason.status).toBe(400); // reallocation requires a reason

    const ok = await request(app)
      .post("/api/allocations/assign")
      .set("Authorization", `Bearer ${adminToken}`)
      .send({ customer_ids: [customerIds[0]], agent_id: agent2Id, reason: "rebalancing" });
    expect(ok.status).toBe(200);

    const a1 = await worklist(agent1Token);
    expect(a1.body.customers.map((c: { loan_number: string }) => c.loan_number)).toEqual(["AV-002"]);
    const a2 = await worklist(agent2Token);
    expect(a2.body.customers.map((c: { loan_number: string }) => c.loan_number)).toEqual(["AV-001"]);

    const logs = await pool.query(
      "SELECT from_agent_id, to_agent_id, reason FROM allocation_logs WHERE customer_id = $1 ORDER BY created_at",
      [customerIds[0]],
    );
    expect(logs.rows).toHaveLength(2);
    expect(logs.rows[1].from_agent_id).toBe(agent1Id);
    expect(logs.rows[1].to_agent_id).toBe(agent2Id);
  });

  it("a field-agent assignment reaches the field agent's worklist as the secondary slot", async () => {
    const res = await request(app)
      .post("/api/allocations/assign-field-agent")
      .set("Authorization", `Bearer ${adminToken}`)
      .send({ customer_ids: [customerIds[2]], agent_id: fieldId });
    // customerIds[2] is unallocated for the primary slot; field assignment is still accepted.
    expect(res.status).toBe(200);

    const wl = await worklist(fieldToken);
    expect(wl.body.total).toBe(1);
    expect(wl.body.customers[0].loan_number).toBe("AV-003");
    expect(wl.body.customers[0].is_field_agent_for_me).toBe(true);
    expect(wl.body.customers[0].is_primary_for_me).toBe(false);
  });

  it("rejects assigning to a non-existent / non-agent target and changes nothing", async () => {
    const res = await request(app)
      .post("/api/allocations/assign")
      .set("Authorization", `Bearer ${adminToken}`)
      .send({ customer_ids: [customerIds[2]], agent_id: "00000000-0000-4000-8000-000000000000" });
    expect(res.status).toBe(404);
    const row = await pool.query("SELECT assigned_agent_id FROM customers WHERE id = $1", [customerIds[2]]);
    expect(row.rows[0].assigned_agent_id).toBeNull();
  });
});
