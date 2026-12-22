import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import request from "supertest";
import { createApp } from "../src/app";
import { pool } from "../src/config/db";
import { hashPassword } from "../src/services/auth-service";

// The OTP echo (`devOtp` in the response) is off by default for safety; this
// suite needs it, and env.ts reads process.env at import time, so set it in a
// hoisted block that runs before the imports above are evaluated.
vi.hoisted(() => {
  process.env.ALLOW_OTP_ECHO = "true";
});

// Kept apart from auth.test.ts on purpose: the per-IP login rate limiter
// (20 / 15 min, in-memory per module instance) is a real security control, and
// these flows make enough login calls that sharing a file with the rest of the
// auth suite would trip it. Each test file gets a fresh limiter.
// Integration tests: require the Postgres container running with migrations applied.
const app = createApp();

const PASSWORD = "Secret@123";
const ADMIN_PHONE = "7000000011";
const AGENT_PHONE = "7000000012";

let agencyId: string;

beforeAll(async () => {
  const agency = await pool.query(
    "INSERT INTO agencies (name) VALUES ('Test Agency (auth-otp.test)') RETURNING id",
  );
  agencyId = agency.rows[0].id;
  const hash = await hashPassword(PASSWORD);
  await pool.query(
    `INSERT INTO users (agency_id, full_name, phone, password_hash, is_agency_admin, designation)
     VALUES ($1, 'OTP Admin', $2, $3, true, 'agency_admin')`,
    [agencyId, ADMIN_PHONE, hash],
  );
  await pool.query(
    `INSERT INTO users (agency_id, full_name, phone, password_hash, is_field_agent, designation)
     VALUES ($1, 'OTP Agent', $2, $3, true, 'field_agent')`,
    [agencyId, AGENT_PHONE, hash],
  );
});

afterAll(async () => {
  await pool.query("DELETE FROM otp_requests WHERE user_id IN (SELECT id FROM users WHERE agency_id = $1)", [agencyId]);
  await pool.query("DELETE FROM refresh_tokens WHERE user_id IN (SELECT id FROM users WHERE agency_id = $1)", [agencyId]);
  await pool.query("DELETE FROM users WHERE agency_id = $1", [agencyId]);
  await pool.query("DELETE FROM agencies WHERE id = $1", [agencyId]);
  await pool.end();
});

describe("OTP password reset", () => {
  it("full flow: request OTP (dev returns it), reset password, old sessions revoked", async () => {
    const login = await request(app)
      .post("/api/auth/login")
      .send({ phone: ADMIN_PHONE, password: PASSWORD });

    const otpRes = await request(app)
      .post("/api/auth/otp/request")
      .send({ phone: ADMIN_PHONE });
    expect(otpRes.status).toBe(200);
    expect(otpRes.body.devOtp).toMatch(/^\d{6}$/);

    const newPassword = "NewSecret@456";
    const verify = await request(app)
      .post("/api/auth/otp/verify")
      .send({ phone: ADMIN_PHONE, otp: otpRes.body.devOtp, new_password: newPassword });
    expect(verify.status).toBe(200);

    // Old password no longer works; new one does.
    const oldLogin = await request(app)
      .post("/api/auth/login")
      .send({ phone: ADMIN_PHONE, password: PASSWORD });
    expect(oldLogin.status).toBe(401);

    const newLogin = await request(app)
      .post("/api/auth/login")
      .send({ phone: ADMIN_PHONE, password: newPassword });
    expect(newLogin.status).toBe(200);

    // Pre-reset refresh token was revoked.
    const staleRefresh = await request(app)
      .post("/api/auth/refresh")
      .send({ refresh_token: login.body.refresh_token });
    expect(staleRefresh.status).toBe(401);

    // Reset back so other tests / reruns are unaffected.
    const backOtp = await request(app)
      .post("/api/auth/otp/request")
      .send({ phone: ADMIN_PHONE });
    await request(app)
      .post("/api/auth/otp/verify")
      .send({ phone: ADMIN_PHONE, otp: backOtp.body.devOtp, new_password: PASSWORD });
  });

  it("rejects a wrong OTP and does not leak whether a phone exists on request", async () => {
    const unknown = await request(app)
      .post("/api/auth/otp/request")
      .send({ phone: "7999999998" });
    expect(unknown.status).toBe(200); // same as for a real phone

    await request(app).post("/api/auth/otp/request").send({ phone: AGENT_PHONE });
    const bad = await request(app)
      .post("/api/auth/otp/verify")
      .send({ phone: AGENT_PHONE, otp: "000000", new_password: "Whatever@123" });
    // 400 either way (incorrect OTP), never a success with a guessed code
    expect(bad.status).toBe(400);
  });
});
