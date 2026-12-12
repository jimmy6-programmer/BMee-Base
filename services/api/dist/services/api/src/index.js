"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
require('dotenv').config();
const express_1 = __importDefault(require("express"));
const cors_1 = __importDefault(require("cors"));
const supabase_js_1 = require("@supabase/supabase-js");
const app_1 = require("@project/config/app");
const markets_1 = require("@project/config/markets");
console.log('SUPABASE_URL:', process.env.SUPABASE_URL);
console.log('SUPABASE_ANON_KEY exists:', !!process.env.SUPABASE_ANON_KEY);
const supabase = (0, supabase_js_1.createClient)(process.env.SUPABASE_URL, process.env.SUPABASE_ANON_KEY);
const supabaseAdmin = (0, supabase_js_1.createClient)(process.env.SUPABASE_URL, process.env.SUPABASE_SERVICE_ROLE_KEY, {
    auth: {
        autoRefreshToken: false,
        persistSession: false
    }
});
console.log('Supabase clients created');
const app = (0, express_1.default)();
const PORT = Number(process.env.PORT) || 3001;
const allowedOrigins = [
    ...(process.env.NODE_ENV !== 'production' ? ['http://localhost:5173', 'http://localhost:3000'] : []),
    process.env.ADMIN_ORIGIN,
].filter(Boolean);
app.use((0, cors_1.default)({
    origin: (origin, callback) => {
        if (!origin || allowedOrigins.includes(origin)) {
            callback(null, true);
        }
        else {
            callback(new Error('Not allowed by CORS'));
        }
    },
    credentials: true,
}));
app.use(express_1.default.json());
app.use((req, res, next) => {
    console.log(`${req.method} ${req.path}`);
    next();
});
/**
 * Middleware to verify JWT and attach user to request.
 * Returns 401 if no valid JWT, 403 if not admin.
 */
async function requireAdminAuth(req, res, next) {
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
        res.status(401).json({ error: 'Missing or invalid Authorization header' });
        return;
    }
    const token = authHeader.slice(7); // Remove 'Bearer ' prefix
    try {
        // Verify the JWT and get user
        const { data: { user }, error: authError } = await supabaseAdmin.auth.getUser(token);
        if (authError || !user) {
            res.status(401).json({ error: 'Invalid or expired token' });
            return;
        }
        // Check if user has admin role in the users table
        const { data: profile, error: profileError } = await supabaseAdmin
            .from('users')
            .select('role')
            .eq('id', user.id)
            .single();
        if (profileError || !profile || profile.role !== 'admin') {
            res.status(403).json({ error: 'Admin access required' });
            return;
        }
        // Attach user to request
        req.user = {
            id: user.id,
            email: user.email,
            role: profile.role
        };
        next();
    }
    catch (err) {
        console.error('Auth middleware error:', err);
        res.status(500).json({ error: 'Authentication failed' });
    }
}
/**
 * Optional auth middleware - attaches user if valid token provided
 * but doesn't require admin role.
 */
async function optionalAuth(req, res, next) {
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
        next();
        return;
    }
    const token = authHeader.slice(7);
    try {
        const { data: { user }, error: authError } = await supabaseAdmin.auth.getUser(token);
        if (!authError && user) {
            const { data: profile } = await supabaseAdmin
                .from('users')
                .select('role')
                .eq('id', user.id)
                .single();
            req.user = {
                id: user.id,
                email: user.email,
                role: profile?.role
            };
        }
        next();
    }
    catch {
        next(); // Continue without auth on error
    }
}
// Basic route
app.get('/', (req, res) => {
    console.log('Request received at /');
    res.json({ message: `Welcome to ${app_1.APP_NAME} API` });
});
// Bookings
app.post('/bookings', async (req, res) => {
    const { userId, providerServiceId, bookingDate, bookingTime, notes, deliveryAddress, deliveryCity, deliveryNotes, } = req.body;
    if (!providerServiceId)
        return res.status(400).json({ error: 'providerServiceId is required' });
    // Get provider service with pricing and discount info
    const { data: providerService, error: psError } = await supabaseAdmin
        .from('service_provider_services')
        .select('price, currency, discount_type, discount_value, is_discount_active, service_id, provider_id, service_providers!inner(country)')
        .eq('id', providerServiceId)
        .eq('is_available', true)
        .single();
    if (psError || !providerService)
        return res.status(400).json({ error: 'Provider service not found or unavailable' });
    const providerRecord = Array.isArray(providerService.service_providers)
        ? providerService.service_providers[0]
        : providerService.service_providers;
    const country = providerRecord?.country;
    const currency = providerService.currency;
    const marketCurrencyError = (0, markets_1.getMarketCurrencyError)(country, currency);
    if (marketCurrencyError) {
        return res.status(400).json({ error: marketCurrencyError });
    }
    const bookedPrice = (0, markets_1.roundCurrencyAmount)(providerService.price, currency);
    let appliedDiscount = 0;
    if (providerService.is_discount_active && providerService.discount_type && providerService.discount_value) {
        if (providerService.discount_type === 'percentage') {
            appliedDiscount = bookedPrice * providerService.discount_value / 100;
        }
        else if (providerService.discount_type === 'fixed_amount') {
            appliedDiscount = providerService.discount_value;
        }
    }
    appliedDiscount = (0, markets_1.roundCurrencyAmount)(Math.min(Math.max(appliedDiscount, 0), bookedPrice), currency);
    const finalPrice = (0, markets_1.roundCurrencyAmount)(bookedPrice - appliedDiscount, currency);
    const { data, error } = await supabaseAdmin
        .from('bookings')
        .insert([{
            user_id: userId,
            service_id: providerService.service_id,
            provider_service_id: providerServiceId,
            booking_date: bookingDate,
            booking_time: bookingTime,
            notes,
            total_price: finalPrice,
            booked_price: bookedPrice,
            applied_discount: appliedDiscount,
            final_price: finalPrice,
            provider_name_snapshot: '', // TODO: fetch and set
            service_name_snapshot: '', // TODO: fetch and set
            country,
            currency,
            delivery_address: deliveryAddress,
            delivery_city: deliveryCity,
            delivery_notes: deliveryNotes,
        }]);
    if (error) {
        const message = String(error.message || '').toLowerCase();
        if (message.includes('delivery address is required')) {
            return res.status(400).json({
                error: 'A delivery address is required to book a service. Add your delivery address in your profile before continuing.',
            });
        }
        if (message.includes('delivery city is required')) {
            return res.status(400).json({
                error: 'A delivery city is required to book a service. Add a city to the booking or your profile before continuing.',
            });
        }
        return res.status(400).json({ error });
    }
    res.json(data);
});
app.get('/bookings/:userId', async (req, res) => {
    const { userId } = req.params;
    const { data, error } = await supabaseAdmin
        .from('bookings')
        .select(`
      *,
      services (
        title
      ),
      service_provider_services (
        price,
        discount_type,
        discount_value,
        service_providers (business_name)
      )
    `)
        .eq('user_id', userId);
    if (error)
        return res.status(400).json({ error });
    res.json(data);
});
// Payments
app.post('/payments', async (req, res) => {
    const { bookingId, amount, paymentMethod } = req.body;
    const { data, error } = await supabaseAdmin
        .from('payments')
        .insert([{
            booking_id: bookingId,
            amount,
            payment_method: paymentMethod
        }]);
    if (error)
        return res.status(400).json({ error });
    // Update booking status or handle payment processing
    res.json(data);
});
// Reviews
app.post('/reviews', async (req, res) => {
    const { userId, providerId, bookingId, rating, reviewText } = req.body;
    const { data, error } = await supabaseAdmin
        .from('reviews_ratings')
        .insert([{
            user_id: userId,
            provider_id: providerId,
            booking_id: bookingId,
            rating,
            review_text: reviewText
        }]);
    if (error)
        return res.status(400).json({ error });
    // Update provider rating
    // Business logic for average rating
    res.json(data);
});
// Service Providers (Admin only)
app.post('/providers', async (req, res) => {
    console.log('POST /providers called with body:', req.body);
    const { business_name, description, category, country, location, image_url } = req.body;
    if (!business_name || !category || !country || !location) {
        console.log('Missing required fields');
        return res.status(400).json({ error: 'Missing required fields' });
    }
    try {
        const { data, error } = await supabaseAdmin
            .from('service_providers')
            .insert([{
                business_name,
                description,
                category,
                country,
                location,
                image_url,
                user_id: 'test-admin-id', // Temporary
            }]);
        console.log('Supabase insert result:', { data, error });
        if (error) {
            console.error('Database error:', error);
            return res.status(400).json({ error: error.message });
        }
        console.log('Provider created successfully:', data);
        res.json({ success: true, data });
    }
    catch (err) {
        console.error('Server error:', err);
        res.status(500).json({ error: 'Internal server error' });
    }
});
// Support Tickets
app.post('/support/tickets', async (req, res) => {
    const { userId, subject, description, category, priority } = req.body;
    const { data, error } = await supabaseAdmin
        .from('support_tickets')
        .insert([{
            user_id: userId,
            subject,
            description,
            category,
            priority
        }]);
    if (error)
        return res.status(400).json({ error });
    res.json(data);
});
app.post('/support/messages', async (req, res) => {
    const { ticketId, senderId, message, isAdmin } = req.body;
    const { data, error } = await supabaseAdmin
        .from('ticket_messages')
        .insert([{
            ticket_id: ticketId,
            sender_id: senderId,
            message,
            is_admin: isAdmin
        }]);
    if (error)
        return res.status(400).json({ error });
    res.json(data);
});
app.get('/support/tickets/:userId', async (req, res) => {
    const { userId } = req.params;
    const { data, error } = await supabaseAdmin
        .from('support_tickets')
        .select(`
      *,
      ticket_messages (*)
    `)
        .eq('user_id', userId);
    if (error)
        return res.status(400).json({ error });
    res.json(data);
});
// Add more routes for providers, services, etc.
// Notification history - requires admin auth
app.get('/notifications/history', requireAdminAuth, async (req, res) => {
    try {
        const adminId = req.user.id;
        const { data, error } = await supabaseAdmin
            .from('notifications')
            .select('id, title, message, type, created_at')
            .order('created_at', { ascending: false })
            .limit(50);
        if (error) {
            console.error('Error fetching notification history:', error);
            return res.status(400).json({ error: error.message });
        }
        const grouped = data?.reduce((acc, notification) => {
            const notificationHour = new Date(notification.created_at).getTime() / (1000 * 60 * 60);
            const existing = acc.find((n) => n.title === notification.title &&
                n.type === notification.type &&
                Math.floor(new Date(n.created_at).getTime() / (1000 * 60 * 60)) ===
                    Math.floor(notificationHour));
            if (existing) {
                existing.recipient_count = (existing.recipient_count || 1) + 1;
            }
            else {
                acc.push({
                    id: `${notification.title}-${Math.floor(notificationHour)}`,
                    title: notification.title,
                    message: notification.message,
                    type: notification.type,
                    created_at: notification.created_at,
                    recipient_count: 1,
                });
            }
            return acc;
        }, []) || [];
        res.json(grouped);
    }
    catch (err) {
        console.error('Server error:', err);
        res.status(500).json({ error: err.message || 'Internal server error' });
    }
});
// Notifications (Admin only) - requires admin auth and idempotency
app.post('/notifications/send', requireAdminAuth, async (req, res) => {
    const { audience, title, message, type, idempotency_key, user_ids } = req.body;
    const adminId = req.user.id;
    if (!title) {
        return res.status(400).json({ error: 'Title is required' });
    }
    if (!idempotency_key) {
        return res.status(400).json({ error: 'idempotency_key is required' });
    }
    // Validate audience
    const validAudiences = ['all', 'active', 'inactive', 'user_ids'];
    if (!validAudiences.includes(audience)) {
        return res.status(400).json({ error: `Invalid audience. Must be one of: ${validAudiences.join(', ')}` });
    }
    // Validate type
    const validTypes = ['booking', 'payment', 'review', 'promotion', 'system'];
    if (type && !validTypes.includes(type)) {
        return res.status(400).json({ error: `Invalid type. Must be one of: ${validTypes.join(', ')}` });
    }
    // If audience is user_ids, validate the array
    let targetUsers = [];
    if (audience === 'user_ids') {
        if (!Array.isArray(user_ids) || user_ids.length === 0) {
            return res.status(400).json({ error: 'user_ids array is required for audience=user_ids' });
        }
        // Verify all user_ids exist and are not admins
        const { data: users, error: usersError } = await supabaseAdmin
            .from('users')
            .select('id')
            .in('id', user_ids)
            .neq('role', 'admin');
        if (usersError)
            throw usersError;
        targetUsers = users?.map((u) => u.id) || [];
        if (targetUsers.length !== user_ids.length) {
            return res.status(400).json({ error: 'One or more user_ids not found or are admins' });
        }
    }
    try {
        // Get target users based on audience (if not user_ids which was handled above)
        if (audience !== 'user_ids') {
            if (audience === "all") {
                const { data, error } = await supabaseAdmin.from("users").select("id").neq("role", "admin");
                if (error)
                    throw error;
                targetUsers = data?.map((u) => u.id) || [];
            }
            else if (audience === "active") {
                const thirtyDaysAgo = new Date();
                thirtyDaysAgo.setDate(thirtyDaysAgo.getDate() - 30);
                const { data, error } = await supabaseAdmin
                    .from("bookings")
                    .select("user_id")
                    .gte("created_at", thirtyDaysAgo.toISOString())
                    .neq("status", "cancelled");
                if (error)
                    throw error;
                targetUsers = [...new Set(data?.map((b) => b.user_id) || [])];
            }
            else if (audience === "inactive") {
                const thirtyDaysAgo = new Date();
                thirtyDaysAgo.setDate(thirtyDaysAgo.getDate() - 30);
                const { data: activeUsers } = await supabaseAdmin
                    .from("bookings")
                    .select("user_id")
                    .gte("created_at", thirtyDaysAgo.toISOString());
                const activeUserIds = [...new Set(activeUsers?.map((b) => b.user_id) || [])];
                const { data: allUsers } = await supabaseAdmin.from("users").select("id").neq("role", "admin");
                targetUsers = allUsers?.filter((u) => !activeUserIds.includes(u.id)).map((u) => u.id) || [];
            }
        }
        console.log(`Sending notification to ${targetUsers.length} users`);
        // Use atomic RPC to create notifications and delivery records in a single transaction
        // The RPC handles idempotency atomically:
        // - New key: creates notifications, returns notification_ids
        // - Completed key: returns original notification_ids (idempotent replay)
        // - Pending key: raises exception (409)
        // - Failed key: allows retry, creates notifications
        const { data, error } = await supabaseAdmin.rpc('create_notifications_with_deliveries', {
            p_admin_id: adminId,
            p_target_user_ids: targetUsers,
            p_title: title,
            p_message: message || null,
            p_type: type || 'system',
            p_idempotency_key: idempotency_key,
            p_audience: audience,
            p_dispatch_priority: audience === 'user_ids' ? 10 : 0,
        });
        if (error) {
            console.error('Error sending notifications:', error);
            // Map RPC errors to appropriate HTTP status codes
            const errorMessage = error.message || 'Internal server error';
            let statusCode = 400;
            if (errorMessage.includes('still processing')) {
                statusCode = 409;
            }
            else if (errorMessage.includes('Duplicate idempotency_key')) {
                statusCode = 409;
            }
            else if (errorMessage.includes('Invalid notification type')) {
                statusCode = 400;
            }
            return res.status(statusCode).json({ error: errorMessage });
        }
        const notificationIds = data?.map((n) => n.notification_id).filter((id) => id !== null) || [];
        const deliveryCount = data?.[0]?.delivery_count || 0;
        const isIdempotentReplay = notificationIds.length > 0 && targetUsers.length === 0;
        console.log(`Notifications sent successfully: ${targetUsers.length} records, ${deliveryCount} delivery records created for worker processing`);
        res.json({
            success: true,
            count: notificationIds.length,
            notification_ids: notificationIds,
            idempotent: isIdempotentReplay
        });
    }
    catch (err) {
        console.error('Server error:', err);
        const errorMessage = err.message || 'Internal server error';
        let statusCode = 500;
        if (errorMessage.includes('still processing')) {
            statusCode = 409;
        }
        else if (errorMessage.includes('Duplicate idempotency_key')) {
            statusCode = 409;
        }
        else if (errorMessage.includes('Invalid notification type')) {
            statusCode = 400;
        }
        res.status(statusCode).json({ error: errorMessage });
    }
});
if (require.main === module) {
    try {
        const server = app.listen(PORT, '0.0.0.0', () => {
            console.log(`API running on port ${PORT}`);
        });
        server.on('error', (err) => {
            console.error('Server error:', err);
        });
        server.on('listening', () => {
            console.log('Server is listening on port', PORT);
        });
    }
    catch (err) {
        console.error('Failed to start server:', err);
    }
}
exports.default = app;
process.on('uncaughtException', (err) => {
    console.error('Uncaught Exception:', err);
});
process.on('unhandledRejection', (reason, promise) => {
    console.error('Unhandled Rejection at:', promise, 'reason:', reason);
});
