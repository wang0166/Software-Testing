package com.pandora.log.dto;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import com.fasterxml.jackson.annotation.JsonUnwrapped;

import com.pandora.log.dto.AdminDtos.AuditChangeDto;

public final class CrmDtos {
    private CrmDtos() {
    }

    public record CustomerDto(
            Long id, String name, String category, String business,
            String memberTier, LocalDate memberExpiresAt, String maskedContact,
            String ownerName, String remark, String linkedMallMemberId,
            String linkedTicketCardId, Long ownerId, Long departmentId,
            Long teamId, int annualCardUsed, int annualCardLimit,
            boolean sensitive, List<Long> ownerIds, List<String> ownerNames,
            String businessCreditCode, LocalDate lastFollowUpAt,
            LocalDate memberJoinedAt, String memberStatus, @JsonUnwrapped MemberFields member) {
    }

    public record CreateCustomerRequest(
            String name, String category, String business, String memberTier,
            LocalDate memberExpiresAt, String maskedContact, String remark,
            String linkedMallMemberId, String linkedTicketCardId,
            Long ownerId, Long departmentId, Long teamId, Boolean sensitive,
            List<Long> ownerIds, String businessCreditCode,
            String duplicateCheckPhone, String duplicateOverrideReason) {
    }

    public record ProfileChange(String name, String business, String remark) {}
    public record ChangeDecision(String decision, String reason) {}
    public record ChangeRequestDto(Long id, Long customerId, Long applicantId, ProfileChange proposed,
            String status, Long reviewerId, String reviewNote, OffsetDateTime createdAt) {}

    public record OwnerOptionDto(Long id, String label, String detail) {}

    public record DuplicateCheckRequest(String name, String phone, String businessCreditCode) {}
    public record DuplicateCustomerRef(Long id, String name) {}
    public record DuplicateHitDto(DuplicateCustomerRef customer, List<String> matchedFields,
            String reason) {}
    public record DuplicateCheckResult(List<DuplicateHitDto> items) {}

    public record ContactDto(Long id, Long customerId, String name, String position,
            String phone, String email, String note, boolean isPrimary, String status) {}
    public record ContactListDto(List<ContactDto> items) {}
    public record ContactRequest(String name, String position, String phone, String email,
            String note, Boolean isPrimary, String status) {}

    public record CandidateDto(String id, String label, String detail) {}
    public record LinkSourceRequest(String type, String sourceId) {}
    public record AssignOwnerRequest(Long ownerId, List<Long> ownerIds, String handoverNote) {}

    public record MemberFields(String userName, String memberNote, Long savedAmountFen,
            Integer activityCount, Integer nonWinningCount) {}

    public record OrderFields(@JsonUnwrapped MemberFields member, LocalDate memberExpiresAt,
            String recipientName, String recipientPhone, String recipientAddress, String transactionNumber,
            String courierCompany, String trackingNumber) {}

    public record MallOrderDto(String orderNumber, String productSummary,
            long amountFen, OffsetDateTime orderedAt, String status,
            Long id, Long customerId, String orderNo, String itemSummary,
            OffsetDateTime createdAt, Long paidAmountFen, String paymentStatus, @JsonUnwrapped OrderFields details) {}
    public record TicketUseDto(Long id, String eventName, OffsetDateTime usedAt, Long activityId) {}
    public record TicketPassDto(String cardId, String tier, LocalDate validFrom,
            LocalDate validUntil, int totalCount, int usedCount, int remainingCount,
            List<TicketUseDto> history, String id, String cardNo, String status,
            List<TicketUseDto> usages) {}
    public record BenefitRedemptionDto(Long id, Long benefitId, String benefitName,
            OffsetDateTime redeemedAt, Long operatorId, String operatorName,
            Long activityId, String activityName, String note, boolean corrected,
            String benefitTitle, String activityTitle) {}
    public record RedeemBenefitRequest(Long activityId, String activityTitle, String note) {}
    public record ContractFileDto(Long id, String fileName, OffsetDateTime uploadedAt,
            String archiveStatus, String url, Long employeeId, String fileType,
            String status, String downloadUrl, Long uploadedBy, String uploadedByName,
            Long reviewedBy, String reviewedByName, OffsetDateTime reviewedAt,
            String reviewNote, long version) {}

    public record BenefitDto(
            Long id, Long customerId, String title, int total, int used,
            String serviceStatus, Long version) {
    }

    public record BenefitRequest(String title, Integer total, String serviceStatus, Long version) {}

    public record ActivityDto(
            Long id, Long customerId, String kind, String title, String status,
            LocalDate date, String ownerName, String note,
            List<Long> participantIds, List<String> participantNames,
            String nextPlan, LocalDate nextFollowUpDate) {
    }

    public record CreateActivityRequest(
            Long customerId, String kind, String title, LocalDate date,
            String status, List<Long> participantIds, String note,
            Long revenueAmountFen, String nextPlan, LocalDate nextFollowUpDate) {
    }

    public record UpdateActivityProgressRequest(String status, String note) {}
    public record UpdateActivityRequest(Long customerId, String title, LocalDate date,
            String status, List<Long> participantIds, String note,
            String nextPlan, LocalDate nextFollowUpDate) {}

    public record FollowUpReminderDto(Long activityId, Long customerId, String customerName,
            String title, LocalDate dueDate, String nextPlan, String status, String ownerName) {}
    public record FollowUpReminderList(List<FollowUpReminderDto> items) {}

    public record CustomerAuditDto(Long id, Long customerId, String customerName,
            String action, String operatorName, OffsetDateTime createdAt, String summary,
            String source, List<AuditChangeDto> changes) {}

    public record RevenueSummaryDto(
            String month, long totalAmountFen, long orderCount,
            Map<String, Long> byBusinessFen) {
    }

    public record MallMemberDto(String memberId, String memberName, String memberTier,
            String maskedContact, OffsetDateTime registeredAt, Long customerId,
            String customerName, LocalDate memberExpiresAt, @JsonUnwrapped MemberFields member) {}

    public record MallOrderRowDto(Long id, String orderNumber, String productSummary,
            long amountFen, String status, OffsetDateTime orderedAt, OffsetDateTime paidAt,
            String memberId, String memberName, Long customerId, String customerName,
            Long batchId, Long paidAmountFen, String paymentStatus, @JsonUnwrapped OrderFields details) {}

    public record MallOrderLinkRequest(Long customerId) {}

    public record ImportBatchDto(Long id, String fileName, String status, long version,
            int total, int ready, int duplicate, int invalid, int unmatched, int imported,
            ImportLinkedRowDto linkedRow) {}

    public record ImportLinkedRowDto(Long id, Long customerId, String status) {}

    public record ImportRowDto(Long id, int rowNumber, String orderNumber, String memberName, String memberNote,
            Long customerId, String customerName, Long paidAmountFen, String status,
            String message, String matchType, List<String> matchReasons) {}

    public record ImportRowCandidateDto(Long id, String name, String label, String detail) {}

    public record ImportRowLinkRequest(Long customerId, Long version) {}
    public record ImportCommitRequest(Long version) {}

    public record EmployeeArchiveDto(
            Long id, Long departmentId, String name, String department,
            String duty, String role, String accountStatus,
            LocalDate contractEnd, String contractArchiveStatus) {
    }

    public record CreateEmployeeArchiveRequest(
            Long userId, String name, String department, String duty,
            LocalDate contractEnd, String contractArchiveStatus) {
    }
}
