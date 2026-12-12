<script setup>
import { CirclePlus, RefreshCw, Trash2, UsersRound } from "lucide-vue-next";
import { computed, onMounted, ref, watch } from "vue";
import { RouterLink } from "vue-router";
import { supabase } from "../lib/supabase";
import { useAuthStore } from "../stores/auth";
import { useLedgerStore } from "../stores/ledger";

const authStore = useAuthStore();
const ledgerStore = useLedgerStore();
const members = ref([]);
const isLoadingMembers = ref(false);
const membersError = ref("");
const removingMemberId = ref("");
let memberRequestId = 0;
const isLedgerOwner = computed(
  () => ledgerStore.activeLedger?.owner_id === authStore.user?.id,
);

const roleName = (role) =>
  ({
    owner: "擁有者",
    admin: "管理員",
    member: "成員",
  })[role] || "成員";

const memberInitial = (member) =>
  (member.display_name || member.email || "?").trim().slice(0, 1).toUpperCase();
const memberAvatar = (member) => member.avatar_emoji || memberInitial(member);

const formatJoinedDate = (value) =>
  new Date(value).toLocaleDateString("zh-TW", {
    year: "numeric",
    month: "numeric",
    day: "numeric",
  });

async function loadMembers() {
  const ledgerId = ledgerStore.activeLedgerId;
  const requestId = ++memberRequestId;
  membersError.value = "";
  members.value = [];

  if (!ledgerId || !supabase) {
    isLoadingMembers.value = false;
    return;
  }

  isLoadingMembers.value = true;
  try {
    const { data, error } = await supabase.rpc("list_ledger_members", {
      p_ledger_id: ledgerId,
    });
    if (error) throw error;
    if (requestId === memberRequestId) members.value = data || [];
  } catch (error) {
    if (requestId === memberRequestId) {
      membersError.value = `無法載入群組成員：${error.message}`;
    }
  } finally {
    if (requestId === memberRequestId) isLoadingMembers.value = false;
  }
}

async function removeMember(member) {
  const ledger = ledgerStore.activeLedger;
  if (
    !ledger ||
    !isLedgerOwner.value ||
    member.user_id === ledger.owner_id ||
    member.user_id === authStore.user?.id
  ) {
    return;
  }

  const memberName = member.display_name || member.email || "這位成員";
  const confirmed = window.confirm(
    `確定要將「${memberName}」移出「${ledger.name}」嗎？對方將立即失去此帳本的存取權。`,
  );
  if (!confirmed || removingMemberId.value) return;

  removingMemberId.value = member.user_id;
  membersError.value = "";
  try {
    await ledgerStore.removeMember(ledger.id, member.user_id);
    await loadMembers();
  } catch (error) {
    const details = [error.message, error.details, error.hint]
      .filter(Boolean)
      .join(" ");
    membersError.value = /remove_ledger_member|PGRST202/i.test(details)
      ? "資料庫尚未啟用移除成員功能，請在 Supabase SQL Editor 執行 supabase/member_removal_migration.sql。"
      : error.message || "移除成員失敗。";
  } finally {
    removingMemberId.value = "";
  }
}

watch(() => ledgerStore.activeLedgerId, loadMembers);
watch(
  [
    () => authStore.user?.user_metadata?.display_name,
    () => authStore.user?.user_metadata?.avatar_emoji,
    () => authStore.user?.user_metadata?.avatar_url,
  ],
  loadMembers,
);

onMounted(async () => {
  if (!ledgerStore.ledgers.length) await ledgerStore.fetchLedgers();
  await loadMembers();
});
</script>

<template>
  <section class="page-heading">
    <p class="eyebrow">
      {{ ledgerStore.activeLedger?.name || "歡迎使用分分" }}
    </p>
    <h1>
      群組成員
      <span v-if="ledgerStore.activeLedgerId" class="member-count">{{
        members.length
      }}</span>
    </h1>
  </section>

  <div class="notice" v-if="ledgerStore.activeLedger">
    <UsersRound :size="17" />{{ ledgerStore.activeLedger.name }} 的帳本成員。
  </div>

  <section class="content-card">
    <div class="member-list-heading">
      <h2>所有成員</h2>
      <button
        class="refresh-button"
        :disabled="isLoadingMembers || !ledgerStore.activeLedgerId"
        type="button"
        @click="loadMembers"
      >
        <RefreshCw :size="15" :class="{ spinning: isLoadingMembers }" />重新整理
      </button>
    </div>

    <p v-if="!ledgerStore.activeLedgerId" class="member-state">
      請先建立或選取帳本，才能查看成員。
      <RouterLink class="section-link" to="/ledgers">前往帳本管理</RouterLink>
    </p>
    <p v-else-if="isLoadingMembers" class="member-state" role="status">
      正在載入成員…
    </p>
    <div
      v-else-if="membersError"
      class="member-state member-error"
      role="alert"
    >
      {{ membersError }}
      <p>
        若錯誤指出 RPC 不存在，請在 Supabase SQL Editor 執行
        <strong>supabase/members_migration.sql</strong>。
      </p>
    </div>
    <div v-else-if="!members.length" class="member-state">
      此帳本目前尚無成員資料。
    </div>
    <div v-else class="member-list">
      <article
        v-for="member in members"
        :key="member.user_id"
        class="member-row"
      >
        <span class="avatar member-avatar" aria-hidden="true">
          <img v-if="member.avatar_url" :src="member.avatar_url" alt="" />
          <template v-else>{{ memberAvatar(member) }}</template>
        </span>
        <div class="member-meta">
          <strong>{{
            member.display_name || member.email.split("@")[0]
          }}</strong>
          <span
            >{{ member.email }}・加入於
            {{ formatJoinedDate(member.joined_at) }}</span
          >
        </div>
        <span class="status-pill">{{
          member.user_id === authStore.user?.id ? "你" : roleName(member.role)
        }}</span>
        <button
          v-if="
            isLedgerOwner &&
            member.user_id !== ledgerStore.activeLedger?.owner_id &&
            member.user_id !== authStore.user?.id
          "
          class="remove-member-button"
          type="button"
          :disabled="Boolean(removingMemberId)"
          :aria-label="`移除${member.display_name || member.email}`"
          @click="removeMember(member)"
        >
          <Trash2 :size="15" />
          {{ removingMemberId === member.user_id ? "移除中…" : "移除" }}
        </button>
      </article>
    </div>

    <RouterLink class="primary-button" to="/ledgers" style="margin-top: 12px">
      <CirclePlus :size="18" />前往帳本管理邀請成員
    </RouterLink>
  </section>
</template>

<style scoped>
.member-count {
  display: inline-grid;
  min-width: 25px;
  height: 25px;
  margin-left: 4px;
  padding: 0 6px;
  place-items: center;
  border-radius: 99px;
  color: #27664b;
  background: #e8f1e9;
  font-size: 12px;
  vertical-align: 3px;
}

.member-list-heading {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 4px;
}

.refresh-button {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 7px 0 7px 8px;
  border: 0;
  color: #27664b;
  background: transparent;
  font-size: 11px;
}

.refresh-button:disabled {
  opacity: 0.55;
}

.member-state {
  margin: 12px 0 0;
  padding: 18px 12px;
  border-radius: 14px;
  color: #858b82;
  background: #f8faf7;
  font-size: 12px;
  line-height: 1.55;
  text-align: center;
}

.member-state p {
  margin: 8px 0 0;
  overflow-wrap: anywhere;
}

.member-state strong {
  font-weight: 650;
}

.member-error {
  color: #a23d30;
  background: #fff0ed;
}

.member-list {
  margin-top: 6px;
}

.member-avatar {
  color: #27664b;
  background: #e8f1e9;
  font-size: 19px;
  font-weight: 700;
}

.remove-member-button {
  display: inline-flex;
  flex: 0 0 auto;
  align-items: center;
  gap: 4px;
  padding: 7px 8px;
  border: 1px solid #f0d7d2;
  border-radius: 9px;
  color: #a23d30;
  background: #fff8f6;
  font-size: 11px;
}

.remove-member-button:disabled {
  opacity: 0.55;
}

.spinning {
  animation: spin 1s linear infinite;
}

@keyframes spin {
  to {
    transform: rotate(360deg);
  }
}
</style>
