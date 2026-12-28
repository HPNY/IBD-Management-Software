export interface JwtUser {
  userId: string;
  phone: string | null;
  deviceId?: string;
  /** parse_session：解析；sync_ciphertext：密文同步；push_register：设备令牌；community/drug_review/geo_community：社区能力 */
  scope?:
    | "full"
    | "parse_session"
    | "sync_ciphertext"
    | "push_register"
    | "community"
    | "drug_review"
    | "geo_community"
    | "doctor"
    | "doctor_grant";
  appUserId?: string;
  /** 医生端（M1） */
  role?: string;
  doctorId?: string;
  /** S5-1g：通过 PoP 三元组签发的短会话 JWT 内嵌的公钥指纹（sha256 前 16 字节 hex）。 */
  popKeyHash?: string;
}
