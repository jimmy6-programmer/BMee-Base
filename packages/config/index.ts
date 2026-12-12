// Configuration constants

export { APP_NAME } from './app'

// Support both Vite (VITE_ prefix) and Node (plain) environment variables
const getViteApiUrl = (): string | undefined => {
  try {
    return (import.meta as any).env?.VITE_API_BASE_URL
  } catch {
    return undefined
  }
}

const isProduction = (): boolean => {
  try {
    return (import.meta as any).env?.PROD === true || (import.meta as any).env?.MODE === 'production'
  } catch {
    return typeof process !== 'undefined' && process.env.NODE_ENV === 'production'
  }
}

const resolvedApiUrl =
  getViteApiUrl() ||
  (typeof process !== 'undefined' ? process.env.API_BASE_URL : undefined) ||
  (isProduction() ? undefined : 'http://localhost:3001')

if (isProduction() && !resolvedApiUrl) {
  throw new Error(
    'VITE_API_BASE_URL (or API_BASE_URL) must be set for production builds of the admin dashboard.'
  )
}

export const API_BASE_URL = resolvedApiUrl as string