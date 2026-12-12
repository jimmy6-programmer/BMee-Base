// Shared TypeScript types

export type User = {
  id: string
  email: string
  full_name?: string
  role: 'customer' | 'provider' | 'admin'
  phone?: string
  avatar_url?: string
  created_at: string
  updated_at: string
}

export type ServiceProvider = {
  id: string
  user_id: string
  business_name: string
  description?: string
  category?: string
  location?: string
  rating: number
  total_reviews: number
  is_verified: boolean
  image_url?: string
  created_at: string
  updated_at: string
}

export type Service = {
  id: string
  title: string
  description?: string
  category?: string
  duration_minutes?: number
  image_url?: string
  is_active: boolean
  created_at: string
  updated_at: string
}

export type Booking = {
  id: string
  user_id: string
  service_id: string
  booking_date: string
  booking_time: string
  status: 'pending' | 'completed' | 'cancelled'
  notes?: string
  total_price?: number
  created_at: string
  updated_at: string
}

export type Payment = {
  id: string
  booking_id: string
  amount: number
  currency: string
  status: 'pending' | 'processing' | 'completed' | 'failed' | 'refunded'
  payment_method?: string
  transaction_id?: string
  created_at: string
  updated_at: string
}

export type ReviewRating = {
  id: string
  user_id: string
  provider_id: string
  booking_id: string
  rating?: number
  review_text?: string
  response_text?: string
  response_date?: string
  is_visible: boolean
  created_at: string
  updated_at: string
}

export type Promotion = {
  id: string
  title: string
  description?: string
  promo_code?: string
  discount_type: 'percentage' | 'fixed_amount'
  discount_value: number
  currency: string
  start_date?: string
  end_date?: string
  is_active: boolean
  applicable_to: 'all' | 'services' | 'providers'
  applicable_ids?: string[]
  usage_limit?: number
  usage_count: number
  created_at: string
  updated_at: string
}

export type Notification = {
  id: string
  user_id: string
  title: string
  message?: string
  type: 'booking' | 'payment' | 'review' | 'promotion' | 'system'
  is_read: boolean
  created_at: string
}

export type SupportTicket = {
  id: string
  user_id: string
  subject: string
  description?: string
  status: 'open' | 'in_progress' | 'resolved' | 'closed'
  priority: 'low' | 'medium' | 'high' | 'urgent'
  assigned_to?: string
  category?: string
  created_at: string
  updated_at: string
}



export type TicketMessage = {
  id: string
  ticket_id: string
  sender_id: string
  message: string
  is_admin: boolean
  created_at: string
}