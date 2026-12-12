import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:table_calendar/table_calendar.dart';   // ← Added import

import '../../../shared/providers/providers.dart';

class BookingDateTimeScreen extends ConsumerStatefulWidget {
  const BookingDateTimeScreen({super.key});

  @override
  ConsumerState<BookingDateTimeScreen> createState() => _BookingDateTimeScreenState();
}

class _BookingDateTimeScreenState extends ConsumerState<BookingDateTimeScreen> {
  DateTime _focusedDay = DateTime.now().add(const Duration(days: 1));
  DateTime? _selectedDay;
  TimeOfDay? _selectedTime;

  // Available time slots from 6:00 AM through 12:00 AM (midnight)
  final List<TimeOfDay> _availableTimes = [
    const TimeOfDay(hour: 6, minute: 0),
    const TimeOfDay(hour: 7, minute: 0),
    const TimeOfDay(hour: 8, minute: 0),
    const TimeOfDay(hour: 9, minute: 0),
    const TimeOfDay(hour: 10, minute: 0),
    const TimeOfDay(hour: 11, minute: 0),
    const TimeOfDay(hour: 12, minute: 0),
    const TimeOfDay(hour: 13, minute: 0),
    const TimeOfDay(hour: 14, minute: 0),
    const TimeOfDay(hour: 15, minute: 0),
    const TimeOfDay(hour: 16, minute: 0),
    const TimeOfDay(hour: 17, minute: 0),
    const TimeOfDay(hour: 18, minute: 0),
    const TimeOfDay(hour: 19, minute: 0),
    const TimeOfDay(hour: 20, minute: 0),
    const TimeOfDay(hour: 21, minute: 0),
    const TimeOfDay(hour: 22, minute: 0),
    const TimeOfDay(hour: 23, minute: 0),
    const TimeOfDay(hour: 0, minute: 0),
  ];

  @override
  Widget build(BuildContext context) {
    final currentBooking = ref.watch(currentBookingProvider);

    debugPrint('BOOKING STATE ON DATE SCREEN: ${currentBooking?.service.name ?? 'NULL'} -> ${currentBooking?.provider.name ?? 'NULL'}');

    if (currentBooking == null) {
      debugPrint('ERROR: No booking state in date/time screen');
      return const Scaffold(
        body: Center(child: Text('No booking in progress')),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          "Select Date & Time",
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
         leading: IconButton(
           icon: const Icon(Icons.arrow_back_ios_rounded),
           onPressed: () {
             if (context.canPop()) {
               context.pop();
             }
           },
         ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(20.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Calendar Section
            Text(
              "Select Date",
              style: AppFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 16.h),

            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28.r),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha:0.06), blurRadius: 15)],
              ),
              child: TableCalendar(
                firstDay: DateTime.now(),
                lastDay: DateTime.now().add(const Duration(days: 30)),
                focusedDay: _focusedDay,
                selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
                onDaySelected: (selectedDay, focusedDay) {
                  setState(() {
                    _selectedDay = selectedDay;
                    _focusedDay = focusedDay;
                  });
                },
                calendarStyle: CalendarStyle(
                  selectedDecoration: BoxDecoration(
                    color: const Color(0xFF3B82F6),
                    shape: BoxShape.circle,
                  ),
                  todayDecoration: BoxDecoration(
                    color: const Color(0xFF60A5FA).withValues(alpha:0.5),
                    shape: BoxShape.circle,
                  ),
                  defaultTextStyle: AppFonts.poppins(fontSize: 14.sp),
                  weekendTextStyle: AppFonts.poppins(fontSize: 14.sp),
                ),
                headerStyle: HeaderStyle(
                  titleCentered: true,
                  formatButtonVisible: false,
                  titleTextStyle: AppFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w600),
                ),
              ),
            ),

            SizedBox(height: 32.h),

            // Time Selection
            Text(
              "Select Time",
              style: AppFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 16.h),

            Container(
              padding: EdgeInsets.all(20.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24.r),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha:0.06), blurRadius: 12)],
              ),
              child: Wrap(
                spacing: 10.w,
                runSpacing: 10.h,
                children: _availableTimes.map((time) {
                  final isSelected = _selectedTime?.hour == time.hour && 
                                     _selectedTime?.minute == time.minute;

                  return GestureDetector(
                    onTap: () => setState(() => _selectedTime = time),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
                      decoration: BoxDecoration(
                        color: isSelected ? const Color(0xFF3B82F6) : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(30.r),
                      ),
                      child: Text(
                        time.format(context),
                        style: AppFonts.poppins(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w600,
                          color: isSelected ? Colors.white : Colors.black87,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            SizedBox(height: 40.h),

            // Selected Info Preview
            if (_selectedDay != null && _selectedTime != null)
              Container(
                padding: EdgeInsets.all(20.w),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24.r),
                ),
                child: Column(
                  children: [
                    Text(
                      "Your Appointment",
                      style: AppFonts.poppins(fontSize: 16.sp, fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 12.h),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          "${_selectedDay!.day}/${_selectedDay!.month}/${_selectedDay!.year}",
                          style: AppFonts.poppins(fontSize: 16.sp),
                        ),
                        Text(
                          _selectedTime!.format(context),
                          style: AppFonts.poppins(fontSize: 16.sp),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            SizedBox(height: 40.h),

            // Continue Button
            SizedBox(
              width: double.infinity,
              height: 58.h,
              child: ElevatedButton(
                onPressed: _selectedDay != null && _selectedTime != null
                    ? () {
                        // Save selected date and time to booking state
                        final selectedDateTime = DateTime(
                          _selectedDay!.year,
                          _selectedDay!.month,
                          _selectedDay!.day,
                          _selectedTime!.hour,
                          _selectedTime!.minute,
                        );
                        ref.read(currentBookingProvider.notifier).updateDateTime(selectedDateTime);
                         context.push('/booking/summary');
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF3B82F6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30.r)),
                ),
                child: Text(
                  "Continue to Summary",
                  style: AppFonts.poppins(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),

            SizedBox(height: 40.h),
          ],
        ),
      ),
    );
  }
}
