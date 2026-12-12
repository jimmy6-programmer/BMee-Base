import express from 'express'
import app from './services/api/src/index'

export default app

// Preserve Express type usage for Vercel entrypoint detection.
export type ExpressApplication = express.Application