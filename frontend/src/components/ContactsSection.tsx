import { DeleteOutlined, PlusOutlined } from "@ant-design/icons";
import { Button, Empty, Input, List, Popconfirm, Radio, Space, Tag, Typography, message } from "antd";
import dayjs from "dayjs";
import { useState } from "react";
import { api, errorMessage } from "../api/client";
import { useAuth } from "../auth/AuthContext";
import type { CustomerContact } from "../types";

/** New numbers/addresses learned in the field. The lender's own values stay as they are. */
export default function ContactsSection({
  customerId,
  contacts,
  onChanged,
}: {
  customerId: string;
  contacts: CustomerContact[];
  onChanged: () => void;
}) {
  const { user } = useAuth();
  const [kind, setKind] = useState<CustomerContact["kind"]>("mobile");
  const [value, setValue] = useState("");
  const [saving, setSaving] = useState(false);

  const add = async () => {
    if (!value.trim()) return;
    setSaving(true);
    try {
      await api.post(`/customers/${customerId}/contacts`, { kind, value });
      setValue("");
      onChanged();
    } catch (err) {
      message.error(errorMessage(err));
    } finally {
      setSaving(false);
    }
  };

  const remove = async (id: string) => {
    try {
      await api.delete(`/customers/${customerId}/contacts/${id}`);
      onChanged();
    } catch (err) {
      message.error(errorMessage(err));
    }
  };

  return (
    <div>
      <Typography.Title level={5}>New numbers and addresses</Typography.Title>
      {contacts.length === 0 ? (
        <Empty description="None added yet" image={Empty.PRESENTED_IMAGE_SIMPLE} />
      ) : (
        <List
          size="small"
          bordered
          dataSource={contacts}
          renderItem={(c) => (
            <List.Item
              actions={
                // The server also lets managers remove others' entries, and rejects anyone else.
                c.added_by === user?.id
                  ? [
                      <Popconfirm key="remove" title="Remove this entry?" onConfirm={() => remove(c.id)}>
                        <Button size="small" type="text" icon={<DeleteOutlined />} aria-label="Remove" />
                      </Popconfirm>,
                    ]
                  : []
              }
            >
              <Space direction="vertical" size={0}>
                <span>
                  <Tag>{c.kind === "mobile" ? "Mobile" : "Address"}</Tag>
                  {c.value}
                </span>
                <Typography.Text type="secondary" style={{ fontSize: 12 }}>
                  {c.added_by_name}, {dayjs(c.created_at).format("DD MMM YYYY")}
                </Typography.Text>
              </Space>
            </List.Item>
          )}
        />
      )}
      <Space.Compact style={{ width: "100%", marginTop: 8 }}>
        <Radio.Group value={kind} onChange={(e) => setKind(e.target.value)} optionType="button">
          <Radio.Button value="mobile">Mobile</Radio.Button>
          <Radio.Button value="address">Address</Radio.Button>
        </Radio.Group>
        <Input
          value={value}
          onChange={(e) => setValue(e.target.value)}
          onPressEnter={add}
          placeholder={kind === "mobile" ? "10-digit mobile number" : "Full address"}
          maxLength={500}
        />
        <Button type="primary" icon={<PlusOutlined />} loading={saving} disabled={!value.trim()} onClick={add}>
          Add
        </Button>
      </Space.Compact>
    </div>
  );
}
