import { HttpError } from "../middleware/error-handler";

/** SQL expression: the customer's agent-added contacts, newest first. */
export const contactsJson = (alias: string) =>
  `(SELECT COALESCE(json_agg(json_build_object(
       'id', k.id, 'kind', k.kind, 'value', k.value, 'added_by', k.added_by,
       'added_by_name', u.full_name, 'created_at', k.created_at
     ) ORDER BY k.created_at DESC), '[]'::json)
      FROM customer_contacts k JOIN users u ON u.id = k.added_by
     WHERE k.customer_id = ${alias}.id)`;

export function normalizeContact(kind: "mobile" | "address", raw: string): string {
  if (kind === "address") {
    const address = raw.trim();
    if (address.length < 5 || address.length > 500) throw new HttpError(400, "Enter the full address.");
    return address;
  }
  const digits = raw.replace(/[\s\-()]/g, "").replace(/^(\+91|91(?=\d{10}$)|0(?=\d{10}$))/, "");
  if (!/^[6-9]\d{9}$/.test(digits)) throw new HttpError(400, "Enter a 10-digit mobile number.");
  return digits;
}
