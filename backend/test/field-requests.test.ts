import { afterAll, beforeAll, describe, expect, it } from "vitest";
import request from "supertest";
import { createApp } from "../src/app";
import { pool } from "../src/config/db";
import { hashPassword } from "../src/services/auth-service";

const app = createApp();
const PASSWORD = "Secret@123";
const ADMIN = "7970000001";
const AGENT = "7970000002";
const OTHER = "7970000003";

let agencyId: string;
let companyA: string;
let companyB: string;
let mine: string;
let second: string;
const tokens: Record<string, string> = {};

const as = (who: string) => ({ Authorization: `Bearer ${tokens[who]}` });

beforeAll(async () => {
  agencyId = (await pool.query("INSERT INTO agencies (name) VALUES ('Field Req Agency') RETURNING id")).rows[0].id;
  const company = async (name: string) =>
    (await pool.query("INSERT INTO companies (agency_id, name) VALUES ($1, $2) RETURNING id", [agencyId, name])).rows[0]
      .id;
  companyA = await company("FR TVS");
  companyB = await company("FR Bajaj");

  const hash = await hashPassword(PASSWORD);
  const user = async (phone: string, admin: boolean) =>
    (
      await pool.query(
        `INSERT INTO users (agency_id, full_name, phone, password_hash, is_agency_admin, is_field_agent, designation)
         VALUES ($1, $2, $2, $3, $4, $5, $6) RETURNING id`,
        [agencyId, phone, hash, admin, !admin, admin ? "agency_admin" : "field_agent"],
      )
    ).rows[0].id;
  await user(ADMIN, true);
  const agentId = await user(AGENT, false);
  await user(OTHER, false);

  const customer = async (companyId: string, loan: string, custom: object) =>
    (
      await pool.query(
        `INSERT INTO customers (company_id, loan_number, customer_name, mobile_number, custom_fields, assigned_field_agent_id)
         VALUES ($1, $2, $2, '9000000001', $3, $4) RETURNING id`,
        [companyId, loan, JSON.stringify(custom), agentId],
      )
    ).rows[0].id;
  mine = await customer(companyA, "FR-1", { tos: "1,92,396" });
  second = await customer(companyB, "FR-2", { tos: "NA" });

  for (const phone of [ADMIN, AGENT, OTHER]) {
    const res = await request(app).post("/api/auth/login").send({ phone, password: PASSWORD });
    tokens[phone] = res.body.access_token;
  }
});

afterAll(async () => {
  await pool.query("DELETE FROM customers WHERE company_id IN ($1, $2)", [companyA, companyB]);
  await pool.query("DELETE FROM companies WHERE agency_id = $1", [agencyId]);
  await pool.query("DELETE FROM disposition_codes WHERE agency_id = $1", [agencyId]);
  await pool.query("DELETE FROM users WHERE agency_id = $1", [agencyId]);
  await pool.query("DELETE FROM agencies WHERE id = $1", [agencyId]);
  await pool.end();
});

describe("TOS and company filter", () => {
  it("reads TOS from the lender column, tolerating commas and junk", async () => {
    const res = await request(app).get("/api/worklist").set(as(AGENT));
    const byLoan = Object.fromEntries(res.body.customers.map((c: { loan_number: string }) => [c.loan_number, c]));
    expect(Number(byLoan["FR-1"].tos)).toBe(192396);
    expect(byLoan["FR-2"].tos).toBeNull();
    expect(byLoan["FR-1"].contacts).toEqual([]);
  });

  it("filters by one or several companies and offers them as options", async () => {
    const one = await request(app).get(`/api/worklist?company_id=${companyA}`).set(as(AGENT));
    expect(one.body.total).toBe(1);
    expect(one.body.assigned_total).toBe(2);
    const two = await request(app).get(`/api/worklist?company_id=${companyA},${companyB}`).set(as(AGENT));
    expect(two.body.total).toBe(2);
    const options = await request(app).get("/api/worklist/filter-options").set(as(AGENT));
    expect(options.body.companies).toEqual([
      { id: companyB, name: "FR Bajaj" },
      { id: companyA, name: "FR TVS" },
    ]);
  });
});

describe("company and branch filters together", () => {
  it("narrows by both, and offers the branch as an option", async () => {
    const branch = await pool.query("INSERT INTO branches (agency_id, name) VALUES ($1, 'FR Pune') RETURNING id", [
      agencyId,
    ]);
    await pool.query("UPDATE customers SET branch_id = $1 WHERE id = $2", [branch.rows[0].id, mine]);
    const get = (qs: string) => request(app).get(`/api/worklist${qs}`).set(as(AGENT));
    expect((await get("/filter-options")).body.branches).toEqual(["FR Pune"]);
    expect((await get("?customer_branch=FR%20Pune")).body.total).toBe(1);
    expect((await get(`?customer_branch=FR%20Pune&company_id=${companyA}`)).body.total).toBe(1);
    expect((await get(`?customer_branch=FR%20Pune&company_id=${companyB}`)).body.total).toBe(0);
    await pool.query("UPDATE customers SET branch_id = NULL WHERE id = $1", [mine]);
    await pool.query("DELETE FROM branches WHERE id = $1", [branch.rows[0].id]);
  });
});

describe("agent-added contacts", () => {
  const add = (who: string, id: string, body: object) =>
    request(app).post(`/api/customers/${id}/contacts`).set(as(who)).send(body);

  it("normalises a phone number, keeps the lender's, and shows it everywhere", async () => {
    const res = await add(AGENT, mine, { kind: "mobile", value: "+91 98765 43210" });
    expect(res.status).toBe(201);
    expect(res.body.contact.value).toBe("9876543210");

    const list = await request(app).get(`/api/worklist/${mine}`).set(as(AGENT));
    expect(list.body.customer.mobile_number).toBe("9000000001");
    expect(list.body.customer.contacts.map((c: { value: string }) => c.value)).toEqual(["9876543210"]);
    const detail = await request(app).get(`/api/customers/${mine}`).set(as(AGENT));
    expect(detail.body.contacts[0]).toMatchObject({ kind: "mobile", added_by_name: AGENT });
    const search = await request(app).get("/api/worklist?q=9876543210").set(as(AGENT));
    expect(search.body.total).toBe(1);
  });

  it("does not duplicate on a retried add", async () => {
    const res = await add(AGENT, mine, { kind: "mobile", value: "9876543210" });
    expect(res.status).toBe(201);
    const count = await pool.query("SELECT 1 FROM customer_contacts WHERE customer_id = $1", [mine]);
    expect(count.rowCount).toBe(1);
  });

  it("rejects bad input and other agents' customers", async () => {
    expect((await add(AGENT, mine, { kind: "mobile", value: "12345" })).status).toBe(400);
    expect((await add(AGENT, mine, { kind: "address", value: " x " })).status).toBe(400);
    expect((await add(OTHER, second, { kind: "address", value: "12 MG Road, Pune" })).status).toBe(404);
  });

  it("lets only the adder or a manager remove one", async () => {
    const made = await add(ADMIN, mine, { kind: "address", value: "12 MG Road, Pune" });
    const url = `/api/customers/${mine}/contacts/${made.body.contact.id}`;
    expect((await request(app).delete(url).set(as(AGENT))).status).toBe(403);
    expect((await request(app).delete(url).set(as(ADMIN))).status).toBe(204);
  });
});

describe("standard trail codes", () => {
  it("loads once, for admins only", async () => {
    const load = (who: string) => request(app).post("/api/dispositions/load-standard").set(as(who));
    expect((await load(AGENT)).status).toBe(403);
    const first = await load(ADMIN);
    expect(first.status).toBe(201);
    expect(first.body.inserted).toBeGreaterThan(70);
    expect((await load(ADMIN)).status).toBe(409);
    const codes = await request(app).get("/api/dispositions").set(as(AGENT));
    // Same follow-up defaults the cadence migration gave pre-existing codes.
    const by = (key: string, value: string) =>
      codes.body.disposition_codes.find((c: Record<string, unknown>) => c[key] === value);
    expect(by("category", "RNR").followup_after_hours).toBe(4);
    expect(by("category", "WRONG NUMBER")).toMatchObject({ exits_agent_queue: true, routes_to: "data_correction" });
    expect(by("result_code", "PAID")).toMatchObject({ exits_agent_queue: true, routes_to: "closed" });
    expect(codes.body.disposition_codes.filter((c: { channel: string }) => c.channel === "FV").length).toBeGreaterThan(30);
  });
});
