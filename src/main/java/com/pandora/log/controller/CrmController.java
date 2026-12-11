package com.pandora.log.controller;

import java.util.List;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.pandora.log.common.ApiResponse;
import com.pandora.log.common.PageResult;
import com.pandora.log.dto.CrmDtos.ActivityDto;
import com.pandora.log.dto.CrmDtos.BenefitDto;
import com.pandora.log.dto.CrmDtos.CreateActivityRequest;
import com.pandora.log.dto.CrmDtos.CreateCustomerRequest;
import com.pandora.log.dto.CrmDtos.CandidateDto;
import com.pandora.log.dto.CrmDtos.LinkSourceRequest;
import com.pandora.log.dto.CrmDtos.AssignOwnerRequest;
import com.pandora.log.dto.CrmDtos.CustomerDto;
import com.pandora.log.dto.CrmDtos.RevenueSummaryDto;
import com.pandora.log.dto.CrmDtos.MallOrderDto;
import com.pandora.log.dto.CrmDtos.TicketPassDto;
import com.pandora.log.dto.CrmDtos.BenefitRedemptionDto;
import com.pandora.log.dto.CrmDtos.RedeemBenefitRequest;
import com.pandora.log.dto.CrmDtos.UpdateActivityRequest;
import com.pandora.log.dto.CrmDtos.AuditEntryDto;
import com.pandora.log.service.CrmService;

@RestController
@RequestMapping("/api/crm")
public class CrmController {
    private final CrmService service;

    public CrmController(CrmService service) {
        this.service = service;
    }

    @GetMapping("/customers")
    public ApiResponse<PageResult<CustomerDto>> customers(
            @RequestParam(required = false) String keyword,
            @RequestParam(required = false) String category,
            @RequestParam(required = false) String business,
            @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.customers(keyword, category, business, page, size));
    }

    @PostMapping("/customers")
    public ApiResponse<CustomerDto> createCustomer(@RequestBody CreateCustomerRequest request) {
        return ApiResponse.success(service.createCustomer(request));
    }

    @PutMapping("/customers/{customerId}")
    public ApiResponse<CustomerDto> updateCustomer(@PathVariable Long customerId,
            @RequestBody CreateCustomerRequest request) {
        return ApiResponse.success(service.updateCustomer(customerId, request));
    }

    @GetMapping("/customers/{customerId}/candidates")
    public ApiResponse<PageResult<CandidateDto>> candidates(@PathVariable Long customerId,
            @RequestParam String type, @RequestParam(required = false) String keyword,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.candidates(customerId, type, keyword, page, size));
    }

    @PostMapping("/customers/{customerId}/links")
    public ApiResponse<CustomerDto> linkSource(@PathVariable Long customerId,
            @RequestBody LinkSourceRequest request) {
        return ApiResponse.success(service.linkSource(customerId, request));
    }

    @PutMapping("/customers/{customerId}/owner")
    public ApiResponse<CustomerDto> assignOwner(@PathVariable Long customerId,
            @RequestBody AssignOwnerRequest request) {
        return ApiResponse.success(service.assignOwner(customerId, request));
    }

    @GetMapping("/customers/{customerId}/mall-orders")
    public ApiResponse<PageResult<MallOrderDto>> mallOrders(@PathVariable Long customerId,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.mallOrders(customerId, page, size));
    }

    @GetMapping("/customers/{customerId}/ticket-pass")
    public ApiResponse<TicketPassDto> ticketPass(@PathVariable Long customerId) {
        return ApiResponse.success(service.ticketPass(customerId));
    }

    @GetMapping("/customers/{customerId}/benefit-redemptions")
    public ApiResponse<PageResult<BenefitRedemptionDto>> redemptions(@PathVariable Long customerId,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.redemptions(customerId, page, size));
    }

    @GetMapping("/customers/{customerId}/benefits")
    public ApiResponse<List<BenefitDto>> benefits(@PathVariable Long customerId) {
        return ApiResponse.success(service.benefits(customerId));
    }

    @PostMapping("/benefits/{benefitId}/redeem")
    public ApiResponse<BenefitDto> redeem(@PathVariable Long benefitId,
            @RequestBody(required = false) RedeemBenefitRequest request) {
        return ApiResponse.success(service.redeem(benefitId, request));
    }

    @GetMapping("/customers/{customerId}/activities")
    public ApiResponse<List<ActivityDto>> activities(@PathVariable Long customerId) {
        return ApiResponse.success(service.activities(customerId));
    }

    @PostMapping("/activities")
    public ApiResponse<ActivityDto> createActivity(@RequestBody CreateActivityRequest request) {
        return ApiResponse.success(service.createActivity(request));
    }

    @PutMapping("/activities/{activityId}/progress")
    public ApiResponse<ActivityDto> updateActivityProgress(@PathVariable Long activityId,
            @RequestBody com.pandora.log.dto.CrmDtos.UpdateActivityProgressRequest request) {
        return ApiResponse.success(service.updateActivityProgress(activityId, request));
    }

    @PutMapping("/activities/{activityId}")
    public ApiResponse<ActivityDto> updateActivity(@PathVariable Long activityId,
            @RequestBody UpdateActivityRequest request) {
        return ApiResponse.success(service.updateActivity(activityId, request));
    }

    @GetMapping("/customers/{customerId}/audit")
    public ApiResponse<PageResult<AuditEntryDto>> customerAudit(@PathVariable Long customerId,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.customerAudit(customerId, page, size));
    }

    @GetMapping("/revenue/summary")
    public ApiResponse<RevenueSummaryDto> revenue(@RequestParam String month) {
        return ApiResponse.success(service.revenue(month));
    }
}
