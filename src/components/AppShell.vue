<script setup>
import {
  ArrowRight,
  BookOpen,
  CirclePlus,
  HandCoins,
  Menu,
  LogOut,
  Pencil,
  UsersRound,
  X,
  ReceiptText,
} from "lucide-vue-next";
import Cropper from "cropperjs";
import "cropperjs/dist/cropper.css";
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  shallowRef,
  watch,
} from "vue";
import { RouterLink, RouterView, useRoute } from "vue-router";
import { useAuthStore } from "../stores/auth";
import { useExpenseStore } from "../stores/expense";
import { useLedgerStore } from "../stores/ledger";
import { supabase } from "../lib/supabase";

const authStore = useAuthStore();
const ledgerStore = useLedgerStore();
const expenseStore = useExpenseStore();
const route = useRoute();
const isDrawerOpen = ref(false);
const drawerMembers = ref([]);
const drawerMembersLoading = ref(false);
const drawerMembersError = ref("");
let drawerMemberRequestId = 0;
const isProfileEditorOpen = ref(false);
const profileName = ref("");
const profileAvatarEmoji = ref("");
const profileAvatarUrl = ref("");
const croppedAvatarBlob = ref(null);
const croppedAvatarPreviewUrl = ref("");
const clearAvatarImage = ref(false);
const avatarFileInput = ref(null);
const cropImageElement = ref(null);
const cropSourceUrl = ref("");
const isCropDialogOpen = ref(false);
const isApplyingCrop = ref(false);
const cropper = shallowRef(null);
const isSavingProfile = ref(false);
const profileError = ref("");
const avatarChoices = [
  "🐱",
  "🐶",
  "🦊",
  "🐻",
  "🐹",
  "🦁",
  "🐯",
  "🐨",
  "🐿️",
  "🦙",
  "🦒",
  "🦕",
  "🐬",
  "🐟",
  "🐙",
  "🐜",
  "🦋",
  "🐞",
];
const displayName = computed(
  () =>
    authStore.user?.user_metadata?.display_name ||
    authStore.user?.email ||
    "使用者",
);
const memberInitial = computed(() =>
  (isProfileEditorOpen.value ? profileName.value : displayName.value)
    .trim()
    .slice(0, 1)
    .toUpperCase(),
);
const profileAvatar = computed(() =>
  isProfileEditorOpen.value
    ? profileAvatarEmoji.value || memberInitial.value
    : authStore.user?.user_metadata?.avatar_emoji || memberInitial.value,
);
const visibleProfileAvatarUrl = computed(
  () =>
    croppedAvatarPreviewUrl.value ||
    (clearAvatarImage.value
      ? ""
      : profileAvatarUrl.value ||
        authStore.user?.user_metadata?.avatar_url ||
        ""),
);

function releaseCropper() {
  cropper.value?.destroy();
  cropper.value = null;
}

function releaseCropSource() {
  if (cropSourceUrl.value) URL.revokeObjectURL(cropSourceUrl.value);
  cropSourceUrl.value = "";
}

function releaseCroppedPreview() {
  if (croppedAvatarPreviewUrl.value)
    URL.revokeObjectURL(croppedAvatarPreviewUrl.value);
  croppedAvatarPreviewUrl.value = "";
}

async function handleAvatarSelection(event) {
  const file = event.target.files?.[0];
  event.target.value = "";
  if (!file) return;
  if (!["image/jpeg", "image/png", "image/webp"].includes(file.type)) {
    profileError.value = "請選擇 JPG、PNG 或 WebP 圖片。";
    return;
  }
  if (file.size > 8 * 1024 * 1024) {
    profileError.value = "圖片大小不可超過 8 MB。";
    return;
  }

  profileError.value = "";
  releaseCropper();
  releaseCropSource();
  cropSourceUrl.value = URL.createObjectURL(file);
  isCropDialogOpen.value = true;
  await nextTick();
  if (!cropImageElement.value) return;

  cropper.value = new Cropper(cropImageElement.value, {
    aspectRatio: 1,
    viewMode: 1,
    dragMode: "move",
    autoCropArea: 1,
    background: false,
    guides: true,
    center: true,
    responsive: true,
    checkOrientation: true,
  });
}

function closeCropDialog() {
  isCropDialogOpen.value = false;
  releaseCropper();
  releaseCropSource();
}

async function applyAvatarCrop() {
  if (!cropper.value || isApplyingCrop.value) return;
  isApplyingCrop.value = true;
  try {
    const canvas = cropper.value.getCroppedCanvas({
      width: 512,
      height: 512,
      imageSmoothingEnabled: true,
      imageSmoothingQuality: "high",
    });
    const blob = await new Promise((resolve) =>
      canvas.toBlob(resolve, "image/jpeg", 0.88),
    );
    if (!blob) throw new Error("無法裁切此圖片，請換一張圖片再試。");
    releaseCroppedPreview();
    croppedAvatarBlob.value = blob;
    croppedAvatarPreviewUrl.value = URL.createObjectURL(blob);
    clearAvatarImage.value = false;
    closeCropDialog();
  } catch (error) {
    profileError.value = error.message || "裁切圖片失敗，請再試一次。";
  } finally {
    isApplyingCrop.value = false;
  }
}

function chooseAvatarEmoji(emoji) {
  profileAvatarEmoji.value = emoji;
  croppedAvatarBlob.value = null;
  releaseCroppedPreview();
  clearAvatarImage.value = true;
}

function resetAvatarImage() {
  chooseAvatarEmoji("");
}

function openProfileEditor() {
  profileName.value =
    authStore.user?.user_metadata?.display_name ||
    authStore.user?.email?.split("@")[0] ||
    "";
  profileAvatarEmoji.value = authStore.user?.user_metadata?.avatar_emoji || "";
  profileAvatarUrl.value = authStore.user?.user_metadata?.avatar_url || "";
  croppedAvatarBlob.value = null;
  releaseCroppedPreview();
  clearAvatarImage.value = false;
  profileError.value = "";
  isProfileEditorOpen.value = true;
}

function cancelProfileEditor() {
  isProfileEditorOpen.value = false;
  profileError.value = "";
  croppedAvatarBlob.value = null;
  releaseCroppedPreview();
  clearAvatarImage.value = false;
}

async function saveProfile() {
  const nextName = profileName.value.trim();
  if (!nextName) {
    profileError.value = "請輸入使用者名稱。";
    return;
  }

  isSavingProfile.value = true;
  profileError.value = "";
  try {
    let avatarUrl = clearAvatarImage.value ? null : profileAvatarUrl.value;
    if (croppedAvatarBlob.value) {
      avatarUrl = await authStore.uploadAvatar(croppedAvatarBlob.value);
    }
    await authStore.updateProfile({
      displayName: nextName,
      avatarEmoji: profileAvatarEmoji.value,
      avatarUrl,
    });
    profileAvatarUrl.value = avatarUrl || "";
    isProfileEditorOpen.value = false;
    croppedAvatarBlob.value = null;
    releaseCroppedPreview();
    clearAvatarImage.value = false;
    if (ledgerStore.activeLedgerId)
      await loadDrawerMembers(ledgerStore.activeLedgerId);
  } catch (error) {
    profileError.value = error.message || "無法更新使用者資料，請稍後再試。";
  } finally {
    isSavingProfile.value = false;
  }
}

onBeforeUnmount(() => {
  releaseCropper();
  releaseCropSource();
  releaseCroppedPreview();
});

watch(
  () => route.fullPath,
  () => {
    isDrawerOpen.value = false;
  },
);

watch(
  [isDrawerOpen, () => ledgerStore.activeLedgerId],
  ([isOpen, ledgerId]) => {
    if (isOpen) loadDrawerMembers(ledgerId);
  },
);

async function loadDrawerMembers(ledgerId) {
  const requestId = ++drawerMemberRequestId;
  drawerMembers.value = [];
  drawerMembersError.value = "";
  if (!ledgerId || !supabase) {
    drawerMembersLoading.value = false;
    return;
  }

  drawerMembersLoading.value = true;
  try {
    const { data, error } = await supabase.rpc("list_ledger_members", {
      p_ledger_id: ledgerId,
    });
    if (error) throw error;
    if (requestId === drawerMemberRequestId) drawerMembers.value = data || [];
  } catch (error) {
    if (requestId === drawerMemberRequestId)
      drawerMembersError.value = error.message;
  } finally {
    if (requestId === drawerMemberRequestId) drawerMembersLoading.value = false;
  }
}

const drawerMemberName = (member) =>
  member.display_name || member.email?.split("@")[0] || "帳本成員";
const drawerMemberAvatar = (member) =>
  member.avatar_emoji ||
  drawerMemberName(member).trim().slice(0, 1).toUpperCase();

watch(
  () => ledgerStore.activeLedgerId,
  (ledgerId) => {
    expenseStore.setLedger(ledgerId);
  },
  { immediate: true },
);

onMounted(() => ledgerStore.fetchLedgers());
</script>

<template>
  <div class="app-frame">
    <header class="app-header">
      <RouterLink class="brand" to="/" aria-label="分分首頁">
        <span class="brand-mark"
          ><ReceiptText :size="21" :stroke-width="2.2"
        /></span>
        <span class="brand-name"
          >分分 <span class="brand-caption">SHARE BILL</span></span
        >
      </RouterLink>
      <button
        class="icon-button"
        type="button"
        :aria-label="isDrawerOpen ? '關閉側邊選單' : '開啟側邊選單'"
        :aria-expanded="isDrawerOpen"
        aria-controls="app-side-drawer"
        @click="isDrawerOpen = !isDrawerOpen"
      >
        <X v-if="isDrawerOpen" :size="19" />
        <Menu v-else :size="20" />
      </button>
    </header>

    <main class="app-main">
      <RouterView />
    </main>

    <nav class="bottom-nav" aria-label="主要導覽">
      <RouterLink class="nav-link" to="/" aria-label="首頁">
        <ReceiptText :size="20" />
        <span>首頁</span>
      </RouterLink>
      <RouterLink class="nav-link" to="/ledgers" aria-label="帳本">
        <BookOpen :size="20" />
        <span>帳本</span>
      </RouterLink>
      <RouterLink
        class="nav-link add-link"
        to="/expenses/new"
        aria-label="新增支出"
      >
        <CirclePlus :size="23" />
        <span>記一筆</span>
      </RouterLink>
      <RouterLink class="nav-link" to="/settlements" aria-label="結算">
        <HandCoins :size="20" />
        <span>結算</span>
      </RouterLink>
    </nav>

    <div
      v-if="isDrawerOpen"
      class="drawer-backdrop"
      @click.self="isDrawerOpen = false"
    >
      <aside
        id="app-side-drawer"
        class="side-drawer"
        role="dialog"
        aria-modal="true"
        aria-label="帳號與成員選單"
      >
        <div class="drawer-heading">
          <div>
            <p class="drawer-eyebrow">目前帳本</p>
            <strong>{{
              ledgerStore.activeLedger?.name || "尚未選擇帳本"
            }}</strong>
          </div>
          <button
            class="icon-button drawer-close"
            type="button"
            aria-label="關閉選單"
            @click="isDrawerOpen = false"
          >
            <X :size="18" />
          </button>
        </div>

        <div class="drawer-profile">
          <span class="drawer-avatar" aria-hidden="true">
            <img
              v-if="visibleProfileAvatarUrl"
              :src="visibleProfileAvatarUrl"
              alt=""
            />
            <template v-else>{{ profileAvatar }}</template>
          </span>
          <span class="drawer-profile-copy">
            <strong>{{ displayName }}</strong>
            <small>{{ authStore.user?.email }}</small>
          </span>
          <button
            class="profile-edit-button"
            type="button"
            aria-label="編輯使用者資訊"
            @click="openProfileEditor"
          >
            <Pencil :size="16" />
          </button>
        </div>

        <form
          v-if="isProfileEditorOpen"
          class="profile-editor"
          @submit.prevent="saveProfile"
        >
          <div class="profile-editor-heading">
            <strong>編輯使用者資訊</strong>
            <button
              class="profile-editor-cancel"
              type="button"
              @click="cancelProfileEditor"
            >
              取消
            </button>
          </div>
          <label class="profile-editor-field">
            <span>使用者名稱</span>
            <input
              v-model="profileName"
              autocomplete="nickname"
              maxlength="40"
              placeholder="輸入使用者名稱"
              required
              type="text"
            />
          </label>
          <fieldset class="profile-avatar-picker">
            <legend>個人頭像</legend>
            <div class="profile-photo-actions">
              <button
                class="profile-photo-upload"
                type="button"
                @click="avatarFileInput?.click()"
              >
                上傳圖片並裁切
              </button>
              <button
                v-if="visibleProfileAvatarUrl"
                class="profile-avatar-reset"
                type="button"
                @click="resetAvatarImage"
              >
                改用 Emoji
              </button>
              <input
                ref="avatarFileInput"
                class="profile-photo-input"
                type="file"
                accept="image/*"
                aria-label="上傳個人頭像圖片"
                @change="handleAvatarSelection"
              />
            </div>
            <div v-if="visibleProfileAvatarUrl" class="profile-photo-preview">
              <img :src="visibleProfileAvatarUrl" alt="裁切後的頭像預覽" />
              <span>儲存後會套用此圖片</span>
            </div>
            <p class="profile-emoji-legend">或選擇 Emoji 頭像</p>
            <div class="profile-avatar-options">
              <button
                v-for="emoji in avatarChoices"
                :key="emoji"
                class="profile-avatar-option"
                :class="{ selected: profileAvatarEmoji === emoji }"
                type="button"
                :aria-label="`選擇 ${emoji} 頭像`"
                :aria-pressed="profileAvatarEmoji === emoji"
                @click="chooseAvatarEmoji(emoji)"
              >
                {{ emoji }}
              </button>
            </div>
            <button
              class="profile-avatar-reset"
              type="button"
              @click="resetAvatarImage"
            >
              重設為名稱首字
            </button>
          </fieldset>
          <p v-if="profileError" class="profile-editor-error" role="alert">
            {{ profileError }}
          </p>
          <button
            class="profile-editor-save"
            type="submit"
            :disabled="isSavingProfile || !profileName.trim()"
          >
            {{ isSavingProfile ? "儲存中…" : "儲存變更" }}
          </button>
        </form>

        <Teleport to="body">
          <div
            v-if="isCropDialogOpen"
            class="avatar-crop-backdrop"
            @click.self="closeCropDialog"
          >
            <section
              class="avatar-crop-dialog"
              role="dialog"
              aria-modal="true"
              aria-labelledby="avatar-crop-title"
            >
              <header class="avatar-crop-header">
                <h2 id="avatar-crop-title">裁切頭像</h2>
                <button
                  class="avatar-crop-close"
                  type="button"
                  aria-label="關閉裁切視窗"
                  @click="closeCropDialog"
                >
                  <X :size="18" />
                </button>
              </header>
              <p class="avatar-crop-hint">拖曳圖片調整顯示範圍，可縮放圖片。</p>
              <div class="avatar-crop-image-wrap">
                <img
                  ref="cropImageElement"
                  :src="cropSourceUrl"
                  alt="正在裁切的頭像圖片"
                />
              </div>
              <footer class="avatar-crop-actions">
                <button
                  class="avatar-crop-cancel"
                  type="button"
                  @click="closeCropDialog"
                >
                  取消
                </button>
                <button
                  class="avatar-crop-apply"
                  type="button"
                  :disabled="!cropper || isApplyingCrop"
                  @click="applyAvatarCrop"
                >
                  {{ isApplyingCrop ? "處理中…" : "套用裁切" }}
                </button>
              </footer>
            </section>
          </div>
        </Teleport>

        <p class="drawer-section-label">帳本資訊</p>
        <div class="drawer-members-heading">
          <span class="drawer-link-icon"><UsersRound :size="18" /></span>
          <strong>群組成員</strong>
          <span v-if="drawerMembers.length" class="drawer-member-count">{{
            drawerMembers.length
          }}</span>
        </div>
        <p v-if="drawerMembersLoading" class="drawer-members-state">
          正在載入成員…
        </p>
        <p
          v-else-if="drawerMembersError"
          class="drawer-members-state drawer-members-error"
        >
          {{ drawerMembersError }}
        </p>
        <p v-else-if="!ledgerStore.activeLedgerId" class="drawer-members-state">
          請先選擇帳本。
        </p>
        <p v-else-if="!drawerMembers.length" class="drawer-members-state">
          目前沒有成員資料。
        </p>
        <div v-else class="drawer-member-list">
          <div
            v-for="member in drawerMembers"
            :key="member.user_id"
            class="drawer-member-row"
          >
            <span class="drawer-member-avatar" aria-hidden="true">
              <img v-if="member.avatar_url" :src="member.avatar_url" alt="" />
              <template v-else>{{ drawerMemberAvatar(member) }}</template>
            </span>
            <span class="drawer-member-copy">
              <strong>{{ drawerMemberName(member) }}</strong>
              <small>{{ member.email }}</small>
            </span>
            <span class="drawer-member-role">{{
              member.user_id === authStore.user?.id
                ? "你"
                : member.role === "owner"
                  ? "擁有者"
                  : member.role === "admin"
                    ? "管理員"
                    : "成員"
            }}</span>
          </div>
        </div>
        <RouterLink class="drawer-all-members" to="/members"
          >查看完整成員資訊 <ArrowRight :size="14"
        /></RouterLink>

        <RouterLink class="drawer-link" to="/ledgers">
          <span class="drawer-link-icon"><BookOpen :size="18" /></span>
          <span
            ><strong>管理帳本</strong
            ><small>切換、建立或邀請加入帳本</small></span
          >
          <ArrowRight :size="16" />
        </RouterLink>

        <button class="drawer-logout" type="button" @click="authStore.signOut">
          <LogOut :size="18" />登出
        </button>
      </aside>
    </div>
  </div>
</template>
