<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  reactive,
  ref,
  watch,
} from 'vue'
import {
  MiuixArrowPreference,
  MiuixBottomSheet,
  MiuixButton,
  MiuixCard,
  MiuixDialog,
  MiuixDivider,
  MiuixIcon,
  MiuixIconButton,
  MiuixRadioButtonPreference,
  MiuixSmallTitle,
  MiuixSnackbarHost,
  MiuixSwitchPreference,
  dismissNewestSnackbar,
  setTheme,
  setThemeMode,
  showSnackbar,
  useTheme,
} from 'miuix-vue'
import {
  Copy,
  Delete,
  FavoritesFill,
  Folder,
  Info,
  Link,
  Lock,
  Music,
  Notes,
  Photos,
  Refresh,
  Tune,
  Unlock,
} from 'miuix-vue/icons'
import markUrl from './assets/mark.png'
import wechatQr from './assets/sponsor-wechat.png'
import alipayQr from './assets/sponsor-alipay.png'
import qqQr from './assets/sponsor-qq.png'
import {
  LANGUAGE_OPTIONS,
  detectSystemLanguage,
  isSupportedLang,
  translate,
} from './i18n'
import {
  baseProfile,
  bridgeName,
  clearLog,
  exec,
  getState,
  isDemo,
  isMMRL,
  mmrlDark,
  needsGrant,
  readLog,
  readStatus,
  run as runCtl,
} from './bridge'

const THEME_KEY = 'autousb.theme'
const LANG_KEY = 'autousb.lang'
const THEME_META_COLOR = { light: '#f7f7f7', dark: '#000000' }

const { theme } = useTheme()

try {
  const saved = localStorage.getItem(THEME_KEY)
  if (saved === 'light' || saved === 'dark') setTheme(saved)
  else if (mmrlDark !== null) setTheme(mmrlDark ? 'dark' : 'light')
  else setThemeMode('system')
} catch {
  setThemeMode('system')
}

watch(theme, (value) => {
  const meta = document.querySelector('meta[name="theme-color"]')
  if (meta) meta.setAttribute('content', THEME_META_COLOR[value] ?? THEME_META_COLOR.light)
})

// ---------------------------------------------------------------------------
// Language
// ---------------------------------------------------------------------------

const langPanel = ref(false)
const langScrollEl = ref(null)
const systemLang = ref(detectSystemLanguage())

function readSavedLang() {
  try {
    const saved = localStorage.getItem(LANG_KEY)
    if (saved === 'auto') return 'auto'
    if (saved && isSupportedLang(saved)) return saved
  } catch {}
  return 'auto'
}

const langMode = ref(readSavedLang())
const activeLang = computed(() =>
  langMode.value === 'auto' ? systemLang.value : langMode.value,
)

function t(key, params) {
  return translate(activeLang.value, key, params)
}

const activeLangNative = computed(() => {
  const found = LANGUAGE_OPTIONS.find((option) => option.id === activeLang.value)
  return found?.native ?? activeLang.value
})

const languageOptions = computed(() =>
  LANGUAGE_OPTIONS.map((option) => ({
    id: option.id,
    title: option.id === 'auto' ? t('lang.auto') : option.native,
    code: option.id === 'auto' ? '' : option.id,
  })),
)

function toggleLangPanel() {
  dismissNewestSnackbar()
  langPanel.value = !langPanel.value
  nextTick(syncLangMask)
}

function syncLangMask() {
  const el = langScrollEl.value
  if (!el) return
  el.classList.toggle(
    'at-end',
    el.scrollTop + el.clientHeight >= el.scrollHeight - 2,
  )
}

function setLanguage(id) {
  langMode.value = id === 'auto' || isSupportedLang(id) ? id : 'auto'
  try {
    localStorage.setItem(LANG_KEY, langMode.value)
  } catch {}
  langPanel.value = false
}

function onSystemLangChange() {
  systemLang.value = detectSystemLanguage()
}

function onDocClick(event) {
  if (!langPanel.value) return
  if (event.target instanceof Element && event.target.closest('.lang-wrap')) return
  langPanel.value = false
}

function onGlobalKeydown(event) {
  if (event.key === 'Escape' && langPanel.value) langPanel.value = false
}

if (typeof window !== 'undefined') {
  window.addEventListener('languagechange', onSystemLangChange)
}

watch(
  activeLang,
  (value) => {
    document.documentElement.setAttribute('lang', value)
  },
  { immediate: true },
)

const state = reactive({
  enabled: '',
  lock: '',
  profile: '',
  onConnect: '',
  daemon: '',
  usb: '',
  functions: '',
  version: '',
  dir: '',
  disable: '',
  uid: '',
  adb: '',
  keys: '',
})

const loading = ref(true)
const refreshing = ref(false)
const busy = ref(false)
const fatal = ref('')
const nowTick = ref(Date.now())
const optimisticEnabled = ref(null)

function applyState(data) {
  state.enabled = data.enabled ?? ''
  state.lock = data.lock ?? ''
  state.profile = data.profile ?? ''
  state.onConnect = data.on_connect ?? ''
  state.daemon = data.daemon ?? ''
  state.usb = data.usb ?? ''
  state.functions = data.functions ?? ''
  state.version = data.version ?? ''
  state.dir = data.dir ?? ''
  state.disable = data.disable ?? ''
  state.uid = data.uid ?? ''
  state.adb = data.adb ?? ''
  state.keys = data.keys ?? ''
}

async function refresh({ silent = false } = {}) {
  if (refreshing.value) return
  if (needsGrant) {
    loading.value = false
    return
  }
  refreshing.value = true
  if (!silent && !state.version) loading.value = true
  try {
    const res = await getState()
    if (res.error) throw new Error(res.error)
    if (!res.data) throw new Error(t('err.noResponse'))
    applyState(res.data)
    fatal.value = ''
  } catch (error) {
    fatal.value = String(error?.message || error) || t('err.noResponse')
  } finally {
    loading.value = false
    refreshing.value = false
    nowTick.value = Date.now()
  }
}

const moduleEnabled = computed(() => state.enabled === '1' && state.disable !== '1')
const daemonRunning = computed(() => Number(state.daemon) > 0)
const locked = computed(() => state.lock === '1')
const currentProfile = computed(() => baseProfile(locked.value ? state.profile : state.onConnect) || 'none')
const selectedMode = computed(() => currentProfile.value)
const canControl = computed(
  () =>
    !needsGrant &&
    state.dir !== '0' &&
    (!state.uid || state.uid === '0'),
)

const MODES = computed(() => [
  { id: 'none', title: t('mode.none.title'), summary: t('mode.none.summary'), icon: Unlock, tone: 'slate' },
  { id: 'mtp', title: t('mode.mtp.title'), summary: t('mode.mtp.summary'), icon: Folder, tone: 'blue' },
  { id: 'rndis', title: t('mode.rndis.title'), summary: t('mode.rndis.summary'), icon: Link, tone: 'orange' },
  { id: 'ptp', title: t('mode.ptp.title'), summary: t('mode.ptp.summary'), icon: Photos, tone: 'violet' },
  { id: 'midi', title: t('mode.midi.title'), summary: t('mode.midi.summary'), icon: Music, tone: 'green' },
])

function formatFunctions(value) {
  const raw = String(value || '')
  if (!raw) return '—'
  if (raw === 'none') return t('fn.none')
  const labels = {
    mtp: 'MTP',
    ptp: 'PTP',
    rndis: 'RNDIS',
    midi: 'MIDI',
    adb: 'ADB',
    ncm: 'NCM',
    hid: 'HID',
    uac1: 'UAC1',
    uac2: 'UAC2',
    mass_storage: t('fn.storage'),
    accessory: t('fn.accessory'),
    audio_source: t('fn.audio'),
  }
  return raw
    .split(',')
    .map((part) => labels[part.trim()] || part.trim())
    .filter(Boolean)
    .join(' + ')
}

function labelOf(value) {
  const base = baseProfile(value)
  const found = MODES.value.find((mode) => mode.id === base)
  if (found) return found.title
  return base === 'none' ? t('fn.none') : base
}

const headline = computed(() => {
  if (loading.value) return t('hero.reading')
  if (state.dir === '0') return t('hero.state.notInstalled')
  if (state.uid && state.uid !== '0') return t('hero.state.root')
  if (!moduleEnabled.value) return t('hero.state.disabled')
  if (!daemonRunning.value) return t('hero.state.stopped')
  return t('hero.state.enabled')
})

const subline = computed(() => {
  if (loading.value) return t('hero.sub.loading')
  if (state.dir === '0') return t('hero.sub.notInstalled')
  if (state.uid && state.uid !== '0') return t('hero.sub.root')
  if (!moduleEnabled.value) return t('hero.sub.disabled')
  if (!daemonRunning.value) return t('hero.sub.stopped')
  return t('hero.sub.target', { name: labelOf(currentProfile.value) })
})

const posture = computed(() => {
  if (loading.value) return 'unknown'
  if (state.dir === '0' || (state.uid && state.uid !== '0')) return 'error'
  if (!moduleEnabled.value) return 'off'
  if (!daemonRunning.value) return 'stopped'
  if (locked.value) return 'locked'
  return 'ok'
})

const modeCode = computed(() => {
  if (posture.value === 'stopped') return 'STOP'
  if (posture.value === 'unknown') return '…'
  if (posture.value === 'off' || posture.value === 'error') return 'OFF'
  return String(currentProfile.value || 'none').toUpperCase()
})

const heroIcon = computed(() => {
  if (posture.value === 'locked') return Lock
  if (posture.value === 'ok') return Link
  return Info
})

const connectionText = computed(() => {
  const map = {
    configured: t('conn.configured'),
    powered: t('conn.powered'),
    'not attached': t('conn.none'),
  }
  return map[state.usb] || state.usb || t('conn.unknown')
})

const functionsText = computed(() => formatFunctions(state.functions))
const targetFunctionsText = computed(() => formatFunctions(currentProfile.value))

const daemonText = computed(() =>
  daemonRunning.value ? t('daemon.running') : t('daemon.stopped'),
)

const leds = computed(() => [
  {
    label: t('led.connect'),
    value: connectionText.value,
    state: state.usb === 'configured' ? 'ok' : state.usb === 'powered' ? 'unknown' : 'open',
  },
  {
    label: t('led.target'),
    value: targetFunctionsText.value,
    state: targetFunctionsText.value === '—' ? 'unknown' : 'ok',
  },
  {
    label: t('led.daemon'),
    value: daemonText.value,
    state: daemonRunning.value ? 'ok' : 'unknown',
  },
])

const enabledChecked = computed(() =>
  optimisticEnabled.value === null ? moduleEnabled.value : optimisticEnabled.value,
)

const diagnostics = computed(() => [
  [t('diag.env'), isDemo ? t('env.demo') : isMMRL ? 'MMRL' : 'KernelSU API'],
  [t('diag.bridge'), isDemo ? t('env.demo') : bridgeName],
  [t('diag.uid'), state.uid || '—'],
  [t('diag.moddir'), '/data/adb/modules/autousb'],
  [t('diag.version'), state.version || '1.1.1'],
  [
    t('diag.moduleState'),
    moduleEnabled.value ? t('diag.enabled') : t('diag.disabled'),
  ],
  [
    t('diag.daemon'),
    daemonRunning.value ? `${t('daemon.running')} (${state.daemon})` : t('daemon.stopped'),
  ],
  [t('diag.usb'), connectionText.value],
  [t('diag.adb'), state.adb === '1' ? 'ON' : state.adb === '0' ? 'OFF' : '—'],
  [t('diag.adbKeys'), state.keys || '0'],
  [t('diag.current'), functionsText.value],
  [t('diag.target'), targetFunctionsText.value],
  [t('diag.mode'), `${t('diag.enabled')} · ${labelOf(currentProfile.value)}`],
  [t('diag.onConnect'), state.onConnect || '—'],
  [t('diag.updated'), lastUpdatedText.value],
])

const lastUpdatedText = computed(() => {
  if (!nowTick.value) return '—'
  const date = new Date(nowTick.value)
  const pad = (n) => String(n).padStart(2, '0')
  return `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`
})

const logSheet = ref(false)
const diagSheet = ref(false)
const sponsorOpen = ref(false)
const sponsorMethod = ref('wechat')
const heartPopping = ref(false)
const logText = ref('')
const logLoading = ref(false)
const statusText = ref('')
const statusLoading = ref(false)
let heartTimer = null

const sponsorMethods = computed(() => [
  { id: 'wechat', label: t('sponsor.wechat'), hint: t('sponsor.wechatHint'), image: wechatQr },
  { id: 'alipay', label: t('sponsor.alipay'), hint: t('sponsor.alipayHint'), image: alipayQr },
  { id: 'qq', label: t('sponsor.qq'), hint: t('sponsor.qqHint'), image: qqQr },
])

const currentSponsor = computed(
  () =>
    sponsorMethods.value.find((method) => method.id === sponsorMethod.value) ??
    sponsorMethods.value[0],
)

const confirmState = reactive({
  open: false,
  title: '',
  summary: '',
  confirmText: '',
  danger: false,
  action: null,
})

function askConfirm(options) {
  dismissNewestSnackbar()
  Object.assign(confirmState, {
    open: true,
    title: '',
    summary: '',
    confirmText: t('confirm.ok'),
    danger: false,
    action: null,
    ...options,
  })
}

async function runConfirm() {
  const action = confirmState.action
  confirmState.open = false
  if (action) await action()
}

function output(result) {
  return String(result?.out ?? '').trim()
}

function firstLine(text) {
  return String(text ?? '').split('\n').map((line) => line.trim()).find(Boolean) ?? ''
}

function shortError(error) {
  const message = firstLine(error?.message ?? error) || t('err.unknown')
  return message.length > 90 ? `${message.slice(0, 90)}…` : message
}

function delay(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms))
}

async function runAction(args, okMessage) {
  if (busy.value || !canControl.value) return
  busy.value = true
  try {
    const result = await runCtl(args)
    const text = output(result)
    if (result.code !== 0 || /^(ERROR|usage|unknown|invalid|sh:)/i.test(text)) {
      throw new Error(text || `#${result.code}`)
    }
    if (okMessage) showSnackbar({ message: okMessage, duration: 'short' })
  } catch (error) {
    showSnackbar({ message: t('toast.fail', { msg: shortError(error) }), duration: 'long' })
  } finally {
    busy.value = false
    await delay(450)
    await refresh({ silent: true })
  }
}

function onToggleEnabled(value) {
  if (busy.value || !canControl.value) return
  if (value) {
    optimisticEnabled.value = true
    runAction('on', t('toast.enabled')).finally(() => {
      optimisticEnabled.value = null
    })
    return
  }
  askConfirm({
    title: t('confirm.disable.title'),
    summary: t('confirm.disable.summary'),
    confirmText: t('confirm.disable.confirm'),
    danger: true,
    action: async () => {
      optimisticEnabled.value = false
      await runAction('off', t('toast.disabled'))
      optimisticEnabled.value = null
    },
  })
}

function onSelectMode(mode) {
  if (busy.value || !canControl.value || selectedMode.value === mode.id) return
  runAction(`lock on ${mode.id}`, t('toast.mode', { name: mode.title }))
}

function reloadDaemon() {
  runAction('reload', t('toast.reloaded'))
}

function openLog() {
  dismissNewestSnackbar()
  logSheet.value = true
  refreshLog()
}

// 日志面板打开时每 2 秒自动刷新，免得用户反复点刷新
let logTimer = null
watch(logSheet, (open) => {
  if (logTimer) {
    clearInterval(logTimer)
    logTimer = null
  }
  if (open) {
    logTimer = setInterval(() => {
      if (!logLoading.value) refreshLog()
    }, 2000)
  }
})

async function refreshLog() {
  logLoading.value = true
  try {
    const result = await readLog()
    logText.value = output(result) || t('sheet.log.empty')
  } catch (error) {
    logText.value = t('sheet.log.readFail', { msg: shortError(error) })
  } finally {
    logLoading.value = false
  }
}

function askClearLog() {
  askConfirm({
    title: t('confirm.clearLog.title'),
    summary: t('confirm.clearLog.summary'),
    confirmText: t('confirm.clearLog.confirm'),
    danger: true,
    action: async () => {
      const result = await clearLog()
      if (result.code !== 0) {
        showSnackbar({
          message: t('sheet.log.clearFail', { msg: firstLine(result.err) || result.code }),
          duration: 'long',
        })
        return
      }
      await refreshLog()
      showSnackbar({ message: t('sheet.log.cleared'), duration: 'short' })
    },
  })
}

async function copyLog() {
  const ok = await copyText(logText.value)
  showSnackbar({
    message: ok ? t('sheet.log.copied') : t('sheet.log.copyFail'),
    duration: 'short',
  })
}

function openDiag() {
  dismissNewestSnackbar()
  diagSheet.value = true
  refreshStatus()
}

async function refreshStatus() {
  statusLoading.value = true
  try {
    const result = await readStatus()
    statusText.value = output(result) || t('sheet.diag.empty')
  } catch (error) {
    statusText.value = t('sheet.diag.readFail', { msg: shortError(error) })
  } finally {
    statusLoading.value = false
  }
}

async function copyDiag() {
  const text = [
    ...diagnostics.value.map(([key, value]) => `${key}: ${value}`),
    '',
    statusText.value,
  ].join('\n')
  const ok = await copyText(text)
  showSnackbar({
    message: ok ? t('sheet.diag.copied') : t('sheet.log.copyFail'),
    duration: 'short',
  })
}

function pulseHeart() {
  heartPopping.value = false
  requestAnimationFrame(() => {
    heartPopping.value = true
    clearTimeout(heartTimer)
    heartTimer = setTimeout(() => {
      heartPopping.value = false
    }, 520)
  })
  try {
    navigator.vibrate?.(10)
  } catch {}
}

async function copyText(text) {
  try {
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(text)
      return true
    }
  } catch {}
  try {
    const area = document.createElement('textarea')
    area.value = text
    area.setAttribute('readonly', '')
    area.style.position = 'fixed'
    area.style.opacity = '0'
    document.body.appendChild(area)
    area.select()
    const ok = document.execCommand('copy')
    area.remove()
    return ok
  } catch {
    return false
  }
}

let themeTransitioning = false

async function applyTheme(next) {
  document.documentElement.classList.remove('m-theme-light')
  setTheme(next)
  try {
    localStorage.setItem(THEME_KEY, next)
  } catch {}
  await nextTick()
}

function themeOrigin(event) {
  const rect = event?.currentTarget?.getBoundingClientRect?.()
  const x = rect ? rect.left + rect.width / 2 : window.innerWidth - 44
  const y = rect ? rect.top + rect.height / 2 : 44
  const radius = Math.hypot(
    Math.max(x, window.innerWidth - x),
    Math.max(y, window.innerHeight - y),
  )
  return { x, y, radius }
}

function toggleTheme(event) {
  if (themeTransitioning) return
  const next = theme.value === 'dark' ? 'light' : 'dark'
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (reduceMotion) {
    applyTheme(next)
    return
  }
  const { x, y, radius } = themeOrigin(event)
  themeTransitioning = true

  if (typeof document.startViewTransition === 'function') {
    try {
      const transition = document.startViewTransition(() => applyTheme(next))
      transition.ready
        .then(() => {
          document.documentElement.animate(
            {
              clipPath: [
                `circle(0px at ${x}px ${y}px)`,
                `circle(${radius}px at ${x}px ${y}px)`,
              ],
            },
            {
              duration: 520,
              easing: 'cubic-bezier(0.22, 1, 0.36, 1)',
              pseudoElement: '::view-transition-new(root)',
            },
          )
        })
        .catch(() => {})
      transition.finished.finally(() => {
        themeTransitioning = false
      })
      return
    } catch {
      themeTransitioning = false
    }
  }

  animateThemeCircle(next, x, y, radius)
}

function animateThemeCircle(next, x, y, radius) {
  const overlay = document.createElement('div')
  overlay.className = 'theme-wipe'
  overlay.style.background = next === 'dark' ? '#000' : '#f7f7f7'
  overlay.style.clipPath = `circle(0px at ${x}px ${y}px)`
  document.body.appendChild(overlay)

  const animation = overlay.animate(
    [
      { clipPath: `circle(0px at ${x}px ${y}px)` },
      { clipPath: `circle(${radius}px at ${x}px ${y}px)` },
    ],
    { duration: 520, easing: 'cubic-bezier(0.22, 1, 0.36, 1)', fill: 'forwards' },
  )

  animation.finished
    .then(async () => {
      await applyTheme(next)
      overlay.classList.add('is-fading')
      window.setTimeout(() => {
        overlay.remove()
        themeTransitioning = false
      }, 240)
    })
    .catch(() => {
      overlay.remove()
      themeTransitioning = false
    })
}

let timer = null
function onVisibility() {
  if (document.visibilityState === 'visible' && !busy.value) refresh({ silent: true })
}

onMounted(() => {
  refresh()
  timer = setInterval(() => {
    if (document.visibilityState === 'visible' && !busy.value) refresh({ silent: true })
  }, 8000)
  document.addEventListener('visibilitychange', onVisibility)
  document.addEventListener('keydown', onGlobalKeydown)
  document.addEventListener('click', onDocClick)
})

onBeforeUnmount(() => {
  if (timer) clearInterval(timer)
  if (heartTimer) clearTimeout(heartTimer)
  if (logTimer) clearInterval(logTimer)
  document.removeEventListener('visibilitychange', onVisibility)
  document.removeEventListener('keydown', onGlobalKeydown)
  document.removeEventListener('click', onDocClick)
  if (typeof window !== 'undefined') {
    window.removeEventListener('languagechange', onSystemLangChange)
  }
})
</script>

<template>
  <div class="app">
    <div class="shell">
      <header class="app-header reveal">
        <div class="brand-mark">
          <img :src="markUrl" alt="" />
        </div>
        <div class="brand-text">
          <h1 class="brand-title">Auto USB</h1>
          <p class="brand-sub">{{ t('header.sub') }}</p>
        </div>
        <div class="header-actions">
          <MiuixIconButton
            :aria-label="t('a11y.refresh')"
            :class="{ 'is-spinning': refreshing }"
            @click="refresh()"
          >
            <MiuixIcon :icon="Refresh" :size="20" />
          </MiuixIconButton>
          <div class="lang-wrap">
            <MiuixIconButton
              :aria-label="t('a11y.language')"
              aria-haspopup="listbox"
              :aria-expanded="langPanel ? 'true' : 'false'"
              :class="{ 'is-accent': langMode !== 'auto', 'is-open': langPanel }"
              @click="toggleLangPanel"
            >
              <svg
                class="lang-glyph"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="1.7"
                stroke-linecap="round"
                stroke-linejoin="round"
                aria-hidden="true"
              >
                <circle cx="12" cy="12" r="9" />
                <path
                  d="M3.2 12h17.6M12 3c2.4 2.7 3.6 5.7 3.6 9s-1.2 6.3-3.6 9c-2.4-2.7-3.6-5.7-3.6-9S9.6 5.7 12 3z"
                />
              </svg>
            </MiuixIconButton>
            <Transition name="lang-pop">
              <div
                v-if="langPanel"
                class="lang-pop"
                role="listbox"
                :aria-label="t('lang.title')"
              >
                <div class="lang-pop__title">{{ t('lang.title') }}</div>
                <div ref="langScrollEl" class="lang-scroll" @scroll.passive="syncLangMask">
                  <button
                    v-for="option in languageOptions"
                    :key="option.id"
                    class="lang-row"
                    type="button"
                    role="option"
                    :aria-selected="langMode === option.id ? 'true' : 'false'"
                    @click="setLanguage(option.id)"
                  >
                    <span class="lang-row__native">{{ option.title }}</span>
                    <span class="lang-row__code">{{ option.code }}</span>
                    <svg class="lang-row__check" viewBox="0 0 24 24" aria-hidden="true">
                      <path d="M5 12.5l4.5 4.5L19 7" />
                    </svg>
                  </button>
                </div>
              </div>
            </Transition>
          </div>
          <MiuixIconButton
            :aria-label="theme === 'dark' ? t('a11y.theme.light') : t('a11y.theme.dark')"
            @click="toggleTheme"
          >
            <span class="theme-toggle-icon">
              <svg
                class="theme-sun"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="1.7"
                stroke-linecap="round"
                aria-hidden="true"
              >
                <circle cx="12" cy="12" r="4.1" />
                <path
                  d="M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.4 5.4l1.6 1.6M17 17l1.6 1.6M18.6 5.4 17 7M7 17l-1.6 1.6"
                />
              </svg>
              <svg
                class="theme-moon"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="1.7"
                stroke-linecap="round"
                stroke-linejoin="round"
                aria-hidden="true"
              >
                <path d="M20.5 14.2A8.6 8.6 0 0 1 9.8 3.5a8.6 8.6 0 1 0 10.7 10.7Z" />
              </svg>
            </span>
          </MiuixIconButton>
        </div>
      </header>

      <MiuixCard v-if="isDemo" class="notice reveal">
        <div class="notice__row">
          <MiuixIcon :icon="Info" :size="18" />
          <div class="notice__copy">
            <b>{{ t('notice.demo.title') }}</b>
            <span>{{ t('notice.demo.text') }}</span>
          </div>
        </div>
      </MiuixCard>

      <MiuixCard v-if="needsGrant" class="notice notice--error reveal">
        <div class="notice__row">
          <MiuixIcon :icon="Info" :size="18" />
          <div class="notice__copy">
            <b>{{ t('notice.grant.title') }}</b>
            <span>{{ t('notice.grant.text') }}</span>
          </div>
        </div>
      </MiuixCard>

      <MiuixCard v-if="fatal" class="notice notice--error reveal">
        <div class="notice__row">
          <MiuixIcon :icon="Info" :size="18" />
          <div class="notice__copy">
            <b>{{ t('notice.fatal.title') }}</b>
            <span>{{ fatal }}</span>
          </div>
        </div>
      </MiuixCard>

      <template v-if="!needsGrant">
        <MiuixCard class="hero reveal" :data-state="posture">
          <div class="hero__body">
            <div class="hero__badge">
              <MiuixIcon :icon="heroIcon" :size="28" />
            </div>
            <div class="hero__copy">
              <span class="hero__eyebrow">
                <i class="live-dot"></i>
                {{ loading ? t('hero.reading') : 'USB SWITCH' }}
              </span>
              <h2 class="hero__title">{{ headline }}</h2>
              <p class="hero__sub">{{ subline }}</p>
            </div>
            <div class="hero__mode">
              <span>MODE</span>
              <b>{{ modeCode }}</b>
            </div>
          </div>

        <div class="hero__leds">
          <div
            v-for="led in leds"
            :key="led.label"
            class="led"
            :class="'is-' + led.state"
          >
            <span class="led__dot"></span>
            <span class="led__label">{{ led.label }}</span>
            <span class="led__value">{{ led.value }}</span>
          </div>
        </div>
      </MiuixCard>

        <MiuixSmallTitle class="section-title">{{ t('section.module') }}</MiuixSmallTitle>
        <MiuixCard class="list-card reveal">
          <MiuixSwitchPreference
            :model-value="enabledChecked"
            :title="t('row.enable.title')"
            :summary="t('row.enable.summary')"
            :disabled="busy || !canControl"
            @update:model-value="onToggleEnabled"
          >
            <template #start>
              <span class="row-icon tone-blue"><MiuixIcon :icon="Link" :size="18" /></span>
            </template>
            <template #end>
              <span v-if="busy" class="row-pending">{{ t('row.pending') }}</span>
            </template>
          </MiuixSwitchPreference>
        </MiuixCard>

        <MiuixSmallTitle class="section-title">{{ t('section.mode') }}</MiuixSmallTitle>
        <MiuixCard class="list-card reveal">
          <template v-for="(mode, index) in MODES" :key="mode.id">
            <MiuixDivider v-if="index" class="row-divider" />
            <MiuixRadioButtonPreference
              :model-value="selectedMode === mode.id"
              :title="mode.title"
              :summary="mode.summary"
              :disabled="busy || !canControl"
              location="end"
              @select="onSelectMode(mode)"
            >
              <template #start>
                <span class="row-icon" :class="'tone-' + mode.tone">
                  <MiuixIcon :icon="mode.icon" :size="18" />
                </span>
              </template>
            </MiuixRadioButtonPreference>
          </template>
        </MiuixCard>

        <MiuixSmallTitle class="section-title">{{ t('section.actions') }}</MiuixSmallTitle>
        <div class="button-stack reveal">
          <MiuixButton
            class="btn-xl btn-blue-xl"
            :disabled="busy || !canControl"
            @click="reloadDaemon"
          >
            <span class="btn-inner">
              <MiuixIcon :icon="Refresh" :size="19" />
              <span>{{ t('action.reload') }}</span>
            </span>
          </MiuixButton>
        </div>

        <MiuixSmallTitle class="section-title">{{ t('section.tools') }}</MiuixSmallTitle>
        <MiuixCard class="list-card reveal">
          <MiuixArrowPreference
            :title="t('row.log.title')"
            :summary="t('row.log.summary')"
            @click="openLog"
          >
            <template #start>
              <span class="row-icon tone-slate"><MiuixIcon :icon="Notes" :size="18" /></span>
            </template>
          </MiuixArrowPreference>
          <MiuixDivider class="row-divider" />
          <MiuixArrowPreference
            :title="t('row.diag.title')"
            :summary="t('row.diag.summary')"
            @click="openDiag"
          >
            <template #start>
              <span class="row-icon tone-slate"><MiuixIcon :icon="Tune" :size="18" /></span>
            </template>
          </MiuixArrowPreference>
        </MiuixCard>

        <footer class="footnote">
          <button class="sponsor-entry" type="button" @click="sponsorOpen = true">
            <MiuixIcon :icon="FavoritesFill" :size="16" />
            <span>{{ t('footer.sponsor') }}</span>
          </button>
          <p class="footnote__meta">Auto USB · GPL-3.0</p>
        </footer>
      </template>
    </div>

    <MiuixBottomSheet v-model="logSheet" :title="t('sheet.log.title')">
      <template #end-action>
        <MiuixIconButton :aria-label="t('sheet.log.refresh')" @click="refreshLog">
          <MiuixIcon :icon="Refresh" :size="19" />
        </MiuixIconButton>
      </template>
      <div class="sheet-body">
        <p class="sheet-hint">{{ t('sheet.log.hint') }}</p>
        <pre class="log-view">{{ logText }}</pre>
        <div class="sheet-actions">
          <MiuixButton class="sheet-btn" @click="copyLog">
            <span class="btn-inner"><MiuixIcon :icon="Copy" :size="17" /><span>{{ t('sheet.log.copy') }}</span></span>
          </MiuixButton>
          <MiuixButton class="sheet-btn sheet-btn--danger" @click="askClearLog">
            <span class="btn-inner"><MiuixIcon :icon="Delete" :size="17" /><span>{{ t('sheet.log.clear') }}</span></span>
          </MiuixButton>
        </div>
      </div>
    </MiuixBottomSheet>

    <MiuixBottomSheet v-model="diagSheet" :title="t('sheet.diag.title')">
      <template #end-action>
        <MiuixIconButton :aria-label="t('sheet.diag.copy')" @click="copyDiag">
          <MiuixIcon :icon="Copy" :size="19" />
        </MiuixIconButton>
      </template>
      <div class="sheet-body">
        <dl class="diag">
          <div v-for="row in diagnostics" :key="row[0]" class="diag__row">
            <dt>{{ row[0] }}</dt>
            <dd>{{ row[1] || '—' }}</dd>
          </div>
        </dl>
        <p class="sheet-hint sheet-hint--top">autousbctl status</p>
        <pre class="log-view log-view--short">{{ statusText || t('sheet.diag.loading') }}</pre>
      </div>
    </MiuixBottomSheet>

    <MiuixDialog v-model="sponsorOpen" :title="t('sponsor.title')">
      <div class="sponsor-card">
        <div class="sponsor-head">
          <button
            class="sponsor-heart"
            :class="{ 'is-popping': heartPopping }"
            type="button"
            :aria-label="t('sponsor.title')"
            @click="pulseHeart"
          >
            <svg class="heart-ring heart-ring--1" viewBox="0 0 24 24" aria-hidden="true">
              <path
                d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z"
              />
            </svg>
            <svg class="heart-ring heart-ring--2" viewBox="0 0 24 24" aria-hidden="true">
              <path
                d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z"
              />
            </svg>
            <MiuixIcon :icon="FavoritesFill" :size="24" />
          </button>
          <p class="sponsor-lead">
            {{ t('sponsor.lead1') }}<br />
            {{ t('sponsor.lead2') }}<br />
            {{ t('sponsor.lead3') }}<br />
            {{ t('sponsor.lead4') }}
          </p>
        </div>
        <div class="sponsor-methods">
          <button
            v-for="method in sponsorMethods"
            :key="method.id"
            class="sponsor-tab"
            :class="{ 'is-active': sponsorMethod === method.id }"
            type="button"
            @click="sponsorMethod = method.id"
          >
            {{ method.label }}
          </button>
        </div>
        <div class="sponsor-qr">
          <img
            :src="currentSponsor.image"
            :alt="t('sponsor.qrAlt', { name: currentSponsor.label })"
          />
        </div>
        <p class="sponsor-hint">{{ currentSponsor.hint }}</p>
        <MiuixButton class="sponsor-close" @click="sponsorOpen = false">
          {{ t('sponsor.close') }}
        </MiuixButton>
      </div>
    </MiuixDialog>

    <MiuixDialog
      v-model="confirmState.open"
      :title="confirmState.title"
      :summary="confirmState.summary"
    >
      <div class="dialog-actions">
        <MiuixButton class="dialog-btn" @click="confirmState.open = false">
          {{ t('confirm.cancel') }}
        </MiuixButton>
        <MiuixButton
          class="dialog-btn"
          :class="{ 'danger-fill': confirmState.danger }"
          type="primary"
          @click="runConfirm"
        >
          {{ confirmState.confirmText }}
        </MiuixButton>
      </div>
    </MiuixDialog>

    <MiuixSnackbarHost />
  </div>
</template>
