package com.pandora.log.dto;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;

public final class CrmDtos {
    private CrmDtos() {
    }

    public record CustomerDto(
            Long id, String name, String category, String business,
            String memberTier, LocalDate memberExpiresAt, String maskedContact,
            String ownerName, String remark, String linkedMallMemberId,
            String linkedTicketCardId, Long ownerId, Long departmentId,
            Long teamId, int annualCardUsed, int annualCardLimit,
            boolean sensitive) {
    }

    public record CreateCustomerRequest(
            String name, String category, String business, String memberTier,
            LocalDate memberExpiresAt, String maskedContact, String remark,
            String linkedMallMemberId, String linkedTicketCardId,
            Long ownerId, Long departmentId, Long teamId, Boolean sensitive) {
    }

    public record CandidateDto(String id, String label, String detail) {}
    public record LinkSourceRequest(String type, String sourceId) {}
    public record AssignOwnerRequest(Long ownerId) {}

    public record MallOrderDto(String orderNumber, String productSummary,
            long amountFen, OffsetDateTime orderedAt, String status,
            Long id, Long customerId, String orderNo, String itemSummary,
            OffsetDateTime createdAt) {}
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
            String serviceStatus) {
    }

    public record ActivityDto(
            Long id, Long customerId, String kind, String title, String status,
            LocalDate date, String ownerName, String note,
            List<Long> participantIds, List<String> participantNames) {
    }

    public record CreateActivityRequest(
            Long customerId, String kind, String title, LocalDate date,
            String status, List<Long> participantIds, String note,
            Long revenueAmountFen) {
    }

    public record UpdateActivityProgressRequest(String status, String note) {}
    public record UpdateActivityRequest(Long customerId, String title, LocalDate date,
            String status, List<Long> participantIds, String note) {}
    public record AuditEntryDto(String action, String operatorName,
            OffsetDateTime createdAt, String summary, String source) {}

    public record RevenueSummaryDto(
            String month, long totalAmountFen, long orderCount,
            Map<String, Long> byBusinessFen) {
    }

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
